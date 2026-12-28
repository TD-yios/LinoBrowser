import net from 'node:net'
import { execFileSync } from 'node:child_process'
import { mkdirSync, writeFileSync, appendFileSync, rmSync } from 'node:fs'
import { setTimeout as delay } from 'node:timers/promises'
import { randomUUID } from 'node:crypto'
import { PNG } from 'pngjs'
import { start, readBook, books, readApi, apiOutput, readRows, rows, click, winners } from './site.mjs'

const SOCK = `${process.env.HOME}/Library/Application Support/Lino/agent.sock`
const ROOT = 'evidence-lino-fixed'

class LinoUDS {
  constructor(sessionId) {
    this.sessionId = sessionId
    this.sock = null
    this.buf = Buffer.alloc(0)
    this.queue = []
  }
  connect() {
    return new Promise((resolve, reject) => {
      const s = net.createConnection(SOCK)
      s.once('connect', () => { this.sock = s; resolve() })
      s.once('error', reject)
      s.on('data', chunk => {
        this.buf = Buffer.concat([this.buf, chunk])
        let idx
        while ((idx = this.buf.indexOf(0x0a)) !== -1) {
          const line = this.buf.subarray(0, idx).toString('utf8')
          this.buf = this.buf.subarray(idx + 1)
          const pending = this.queue.shift()
          if (pending) {
            try { pending.resolve(JSON.parse(line)) }
            catch (e) { pending.reject(e) }
          }
        }
      })
      s.on('close', () => {
        while (this.queue.length) this.queue.shift().reject(new Error('UDS closed'))
      })
    })
  }
  rpc(method, params = {}) {
    return new Promise((resolve, reject) => {
      const payload = JSON.stringify({
        method,
        params: {
          session_id: this.sessionId,
          client: 'bench',
          cli_version: '2.2',
          protocol_version: 2,
          ...params
        }
      }) + '\n'
      this.queue.push({ resolve, reject })
      this.sock.write(payload)
    })
  }
  close() { this.sock?.end() }
}

function linoMemSnapshot() {
  const out = execFileSync('ps', ['-ax', '-o', 'pid=,ppid=,rss=,comm='], { encoding: 'utf8' })
  let totalKib = 0, totalProcs = 0
  const pidMap = new Map()
  for (const line of out.split('\n')) {
    const m = line.trim().match(/^(\d+)\s+(\d+)\s+(\d+)\s+(.*)$/)
    if (!m) continue
    const pid = Number(m[1]), rssKiB = Number(m[3]), comm = m[4]
    if (comm.includes('/Lino.app/Contents/MacOS/Lino') || comm.includes('com.apple.WebKit.')) {
      totalKib += rssKiB
      totalProcs++
      pidMap.set(pid, rssKiB)
    }
  }
  return { totalMiB: round(totalKib / 1024), totalProcs, pidMap }
}

const now = () => performance.now()
const round = x => Math.round(x * 1000) / 1000
const msg = e => e.message?.split('\n')[0].slice(0, 160) || String(e).slice(0, 120)

async function deadline(fn, ms = 10000) {
  let t
  try {
    return await Promise.race([fn(), new Promise((_, reject) => { t = setTimeout(() => reject(Error('deadline ' + ms + ' ms')), ms) })])
  } finally { clearTimeout(t) }
}

function check(v, expected) {
  if (JSON.stringify(v) !== JSON.stringify(expected)) {
    throw Error(`Mismatch: returned ${v?.length ?? typeof v}, expected ${expected.length}`)
  }
}

function picture(bytes, t) {
  const { data, width, height } = PNG.sync.read(bytes)
  if (width !== 1280 || height !== 720) throw Error(`Size ${width}x${height}`)
  function pixel(x, y, r, g, b) {
    const o = (y * width + x) * 4
    if ([r, g, b].some((c, i) => Math.abs(c - data[o + i]) > 12)) {
      throw Error(`Colour mismatch at ${x},${y}: got (${data[o]},${data[o+1]},${data[o+2]}) exp (${r},${g},${b})`)
    }
  }
  pixel(20, 20, 21, 43, 56)
  pixel(70 + t * 48, 304, 238, 101, 55)
  pixel(t === 9 ? 1100 : 500, 365, 20, 133, 117)
  pixel(t === 23 ? 72 : 1180, 236, 231, 238, 236)
}

async function launchLino(sharedSpaceId = null) {
  const sid = 'benchfix_' + randomUUID().slice(0, 8)
  const client = new LinoUDS(sid)
  const baseMem = linoMemSnapshot()
  let ownedSpaceId = null
  let tabId = null
  const close = async () => {
    try {
      if (tabId && !ownedSpaceId) await client.rpc('tab.close', { tab_id: tabId }).catch(() => {})
      if (ownedSpaceId) await client.rpc('space.close', { space: ownedSpaceId }).catch(() => {})
      await client.rpc('session.close').catch(() => {})
    } finally {
      client.close()
    }
  }
  try {
    await client.connect()
    if (sharedSpaceId) {
      const b = await client.rpc('space.bind', { space: sharedSpaceId })
      if (!b.ok) throw Error(b.message || 'space.bind failed')
    } else {
      const sp = await client.rpc('space.create', { name: 'BenchFix-' + sid.slice(-4), emoji: '🧪', ephemeral: true })
      if (!sp.ok) throw Error(sp.message || 'space.create failed')
      ownedSpaceId = sp.space?.id
    }
    const op = await client.rpc('tab.open', { url: 'about:blank', observe: 'none' })
    if (!op.ok) throw Error(op.message || 'tab.open failed')
    tabId = op.tab_id
    await client.rpc('tab.viewport', { tab_id: tabId, width: 1280, height: 720 })

    const mem = () => {
      const cur = linoMemSnapshot()
      let deltaKib = 0, newProcs = 0
      for (const [pid, kib] of cur.pidMap.entries()) {
        const prev = baseMem.pidMap.get(pid)
        if (prev === undefined) { deltaKib += kib; newProcs++ }
        else if (kib > prev) deltaKib += (kib - prev)
      }
      return { mib: round(cur.totalMiB), deltaMib: round(deltaKib / 1024), processes: cur.totalProcs, newProcesses: newProcs }
    }

    return {
      mem,
      close,
      go: async targetUrl => {
        const r = await client.rpc('nav.goto', { tab_id: tabId, url: targetUrl, observe: 'none', until: 'load', timeout_ms: 7000 })
        if (!r.ok) throw Error(r.message || 'nav.goto failed')
      },
      js: async expr => {
        const r = await client.rpc('eval', { tab_id: tabId, expression: expr, max_chars: 1000000 })
        if (!r.ok) throw Error(r.message || 'eval failed')
        const txt = r.text ?? ''
        if (txt.endsWith('...[truncated]')) throw Error(`Truncated at ${txt.length} chars`)
        if (expr.trim().startsWith('!!')) return txt === 'true' || txt === '1'
        try { return JSON.parse(txt) } catch { return txt }
      },
      shot: async () => {
        const r = await client.rpc('inspect.screenshot', { tab_id: tabId, max_width: 1280, format: 'png' })
        if (!r.ok || !r.base64) throw Error(r.message || 'screenshot failed')
        return Buffer.from(r.base64, 'base64')
      }
    }
  } catch (e) {
    await close()
    throw e
  }
}

rmSync(ROOT, { recursive: true, force: true })
mkdirSync(ROOT, { recursive: true })
const { server, url } = await start()
const lots = rows(12000), small = rows(400)
const log = (file, item) => appendFileSync(`${ROOT}/${file}.jsonl`, JSON.stringify(item) + '\n')

try {
  console.log('=== LINO FIXED STRICT SINGLE (5 rounds, native PNG, no workarounds) ===')
  for (let r = 0; r < 5; r++) {
    let a
    async function test(task, fn, verify, id) {
      const begin = now()
      const row = { key: 'lino', r, task, id }
      try {
        const value = await deadline(fn)
        row.ms = round(now() - begin)
        verify?.(value)
        row.ok = true
      } catch (e) {
        row.ms ??= round(now() - begin)
        row.ok = false
        row.error = msg(e)
      }
      if (task === 'dom' && a) Object.assign(row, a.mem())
      log('single', row)
      console.log(`  [lino r=${r}] ${task}${id !== undefined ? '#' + id : ''}: ${row.ms}ms ${row.ok ? 'OK' : 'FAIL: ' + row.error}${row.mib ? ` (total=${row.mib} MiB, delta=${row.deltaMib} MiB)` : ''}`)
      return row
    }
    try {
      const cold = await test('cold', async () => {
        a = await launchLino()
        await a.go(url + '/ping')
        return a.js(`document.querySelector('p').textContent`)
      }, v => check(v, 'ready'))
      if (!a) throw Error(`Launch failed: ${cold.error}`)
      for (let i = 0; i < 5; i++) {
        const id = (r + i) % 5
        await test('book', async () => { await a.go(`${url}/book/${id}?r=${r}`); return a.js(readBook) }, v => check(v, books[id]), id)
      }
      await test('dom', async () => { await a.go(url + '/dom'); return a.js(readRows) }, v => check(v, lots))
      await test('api', async () => {
        const until = now() + 6500
        await a.go(url + '/api')
        while (!await a.js(`!!document.getElementById('complete')`)) {
          if (now() > until) throw Error('No completion marker by 6500 ms')
          await delay(5)
        }
        return a.js(readApi)
      }, v => check(v, apiOutput))
      await test('click', async () => { await a.go(url + '/interaction'); return a.js(click) }, v => check(v, winners))
      await test('png', async () => {
        await a.go(url + '/visual')
        await a.js(`tick(${r})`)
        return a.shot()
      }, bytes => {
        writeFileSync(`${ROOT}/lino-${r}.png`, bytes)
        picture(bytes, r)
      })
    } finally {
      await a?.close()
    }
  }

  console.log('=== LINO FIXED FILM (24 frames, native PNG) ===')
  {
    const dir = `${ROOT}/lino`
    mkdirSync(dir, { recursive: true })
    const a = await launchLino()
    try {
      await a.go(url + '/visual')
      const startT = now()
      const frames = []
      for (let t = 0; t < 24; t++) {
        const s = now()
        const frame = { t }
        try {
          await a.js(`tick(${t})`)
          const data = await deadline(a.shot)
          frame.ms = round(now() - s)
          frame.at = round(now() - startT)
          writeFileSync(`${dir}/${String(t).padStart(2, '0')}.png`, data)
          picture(data, t)
          frame.ok = true
        } catch (e) {
          frame.ms ??= round(now() - s)
          frame.error = msg(e)
          frame.ok = false
          if (!frame.at) { frames.push(frame); break }
        }
        frames.push(frame)
      }
      const ms = round(now() - startT), valid = frames.filter(x => x.ok).length
      log('film', { key: 'lino', task: 'film', ms, valid, frames })
      console.log(`  [film lino] ${valid}/24 valid in ${ms}ms (median frame ${round(frames.map(f=>f.ms).sort((x,y)=>x-y)[Math.floor(frames.length/2)])}ms) ${frames.find(x => !x.ok)?.error || ''}`)
    } finally {
      await a.close()
    }
  }

  console.log('=== LINO FIXED LOAD (1 & 4 workers, 3 batches x 16 pages) ===')
  for (const n of [1, 4]) {
    let sharedClient = null, sharedSpaceId = null, workers = []
    try {
      if (n > 1) {
        sharedClient = new LinoUDS('benchfix_load_mgr_' + randomUUID().slice(0, 6))
        await sharedClient.connect()
        const sp = await sharedClient.rpc('space.create', { name: `BenchFixLoad-${n}`, emoji: '🧪', ephemeral: true })
        sharedSpaceId = sp.space?.id
      }
      const pool = await Promise.allSettled(Array.from({ length: n }, () => launchLino(sharedSpaceId)))
      workers = pool.filter(x => x.status === 'fulfilled').map(x => x.value)
      if (workers.length !== n) throw pool.find(x => x.status === 'rejected').reason
      const job = async (a, id) => {
        const s = now()
        try {
          const value = await deadline(async () => {
            await a.go(`${url}/batch/${id}`)
            return a.js(`[document.querySelector("output").textContent,${readRows}]`)
          })
          check(value, [String(id), small])
          return { id, ok: true, ms: round(now() - s) }
        } catch (e) {
          return { id, ok: false, ms: round(now() - s), error: msg(e) }
        }
      }
      await Promise.all(workers.map((a, i) => job(a, i)))
      for (let r = 0; r < 3; r++) {
        const s = now()
        const parts = await Promise.all(workers.map(async (a, i) => {
          const out = []
          for (let j = 0; j < 16; j++) out.push(await job(a, 10000 * r + 100 * i + j + 10))
          return out
        }))
        const ms = round(now() - s), jobs = parts.flat(), valid = jobs.filter(x => x.ok).length
        console.log(`  [load lino n=${n} r=${r}] ${valid}/${jobs.length} valid in ${ms}ms -> ${round(1000 * valid / ms)} pages/s ${jobs.find(x => !x.ok)?.error || ''}`)
        log('load', { key: 'lino', n, r, task: 'burst', ms, valid, jobs })
      }
    } finally {
      await Promise.all(workers.map(a => a.close().catch(() => {})))
      if (sharedClient) {
        if (sharedSpaceId) await sharedClient.rpc('space.close', { space: sharedSpaceId }).catch(() => {})
        await sharedClient.rpc('session.close').catch(() => {})
        sharedClient.close()
      }
    }
  }

  console.log('=== LINO FIXED SOAK (8 workers x 30s) ===')
  {
    let sharedClient = null, sharedSpaceId = null, workers = []
    const expected = JSON.stringify(small)
    const checkJob = async (a, id) => {
      await a.go(`${url}/batch/${id}`)
      const value = await a.js(`[document.querySelector('output').textContent,${readRows}]`)
      return value[0] === String(id) && JSON.stringify(value[1]) === expected
    }
    try {
      sharedClient = new LinoUDS('benchfix_soak_mgr_' + randomUUID().slice(0, 6))
      await sharedClient.connect()
      const sp = await sharedClient.rpc('space.create', { name: 'BenchFixSoak-8', emoji: '🧪', ephemeral: true })
      sharedSpaceId = sp.space?.id
      const pool = await Promise.allSettled(Array.from({ length: 8 }, () => launchLino(sharedSpaceId)))
      workers = pool.filter(x => x.status === 'fulfilled').map(x => x.value)
      if (workers.length !== 8) throw pool.find(x => x.status === 'rejected').reason
      const warm = await Promise.all(workers.map((a, i) => deadline(() => checkJob(a, i))))
      if (!warm.every(Boolean)) throw Error(`Invalid warmup lino`)
      const before = workers[0].mem()
      const startT = now()
      const lanes = await Promise.all(workers.map(async (a, i) => {
        const jobs = []
        while (now() - startT < 30000) {
          const id = 100000 * (i + 1) + jobs.length
          const s = now(), job = { id, at: round(s - startT) }
          try { job.ok = await deadline(() => checkJob(a, id)) }
          catch (e) { job.ok = false; job.error = msg(e) }
          job.ms = round(now() - s)
          jobs.push(job)
          if (jobs.length >= 5 && jobs.slice(-5).every(j => !j.ok)) break
        }
        return jobs
      }))
      const ms = round(now() - startT), after = workers[0].mem(), jobs = lanes.flat(), valid = jobs.filter(x => x.ok).length
      console.log(`  [soak lino] ${valid}/${jobs.length} valid in ${ms}ms -> ${round(valid * 1000 / ms)} pages/s (mem ${before.mib} -> ${after.mib} MiB)`)
      log('soak', { key: 'lino', ms, before: [before], after: [after], valid, jobs })
    } finally {
      await Promise.all(workers.map(a => a.close().catch(() => {})))
      if (sharedClient) {
        if (sharedSpaceId) await sharedClient.rpc('space.close', { space: sharedSpaceId }).catch(() => {})
        await sharedClient.rpc('session.close').catch(() => {})
        sharedClient.close()
      }
    }
  }
} finally {
  server.closeAllConnections()
  server.close()
}
