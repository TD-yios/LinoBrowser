# Lino Browser — `browser-benchmark` 原始测试数据与复现说明

本目录保存基于 [Atharvsinh-codez/browser-benchmark](https://github.com/Atharvsinh-codez/browser-benchmark) 对 **Lino Browser** 及同机 **Google Chrome 159** 执行完整离线自动化基准测试的全部原始记录、未修改 PNG 截图、独立校验脚本与复现脚本。

![Lino Browser 基准测试](../../../assets/lino-browser-benchmark-zh.jpg)

## 测试环境

| 项目 | 配置 |
| --- | --- |
| 硬件 | Apple M1 · 8 Core · 8 GiB RAM |
| 操作系统 | macOS 27.2.1 (Build 26B131) |
| 运行时 | Node.js v24.18.0 · Python 3.14.6 · Pillow 13.0.0 |
| Lino 构建 | Lino 1.7.0 · Release (`arm64`) · commit `6d87bd3` · 原生 UDS (`~/Library/Application Support/Lino/agent.sock`) |
| 同机基线 | Google Chrome 159.0.8154.113 Headless (`puppeteer-core`) |

## 同机实测汇总（Apple M1 8GB）

| 指标 | Lino (Release) | Chrome 159 (M1 同机) |
| --- | ---: | ---: |
| **任务通过率 (`/60`)** | **60.0 / 60** | 60.0 / 60 |
| **Cold Launch (`ms ↓`)** | **177.8** (5/5) | 1,572.8 (5/5) |
| **Catalog (`25 pages · ms ↓`)** | **14.2** (25/25, p95 26.4) | 19.6 (25/25, p95 90.8) |
| **12,000 Rows DOM (`ms ↓`)** | 525.4 (5/5) | **256.0** (5/5) |
| **24 Async Fetches (`ms ↓`)** | 92.9 (5/5) | **49.2** (5/5) |
| **Click & Sort 2.5k Rows (`ms ↓`)** | 58.0 (5/5) | **42.1** (5/5) |
| **1280×720 Screenshot (`ms ↓`)** | **72.3** (5/5, 原生 PNG) | 156.3 (5/5) |
| **24-Frame Sequence (`valid · ms`)** | **24/24 · 754.4 ms** (中位 14.4 ms/帧) | 24/24 · 1,624.5 ms (中位 51.6 ms/帧) |
| **1-Worker Burst (`pages/s ↑`)** | 32.8 (48/48, 范围 30.3–56.4) | **56.7** (48/48) |
| **4-Worker Burst (`pages/s ↑`)** | **95.5** (188/192, 峰 110.0, p95 85.9 ms) | 29.6 (192/192, p95 367.7 ms) |
| **8-Worker 30s Soak (`pages/s ↑`)** | **114.5** (3,438/3,452, p95 96.0 ms) | 28.0 (844/844, p95 488.6 ms) |
| **内存 RSS (`MiB ↓`)** | **230.3 Δ** / 590.1 总 | 747.9 |
| **同机 M1 评分 (`/100`)** | **100.00** | 72.36 *(按总 RSS: 79.57)* |

> **口径与局限说明（透明披露）**：
> - **平台差异**：上游仓库原榜单运行在 Linux x86-64（Ubuntu 24.04 · 4 vCPU AMD EPYC · 16 GiB RAM）；Lino 为原生 macOS AppKit/`WKWebView` 应用，故同机对照以本机 Google Chrome 159 为基准，跨机折算分（`78.35` 增量 RSS / `75.71` 总 RSS）仅作量级参考。
> - **内存口径**：macOS 无 Linux `/proc/<pid>/smaps_rollup` PSS，采用 `ps` 进程树 RSS；因测试期间 Lino 同时保留了 14 个既有用户标签页，数据中同时记录了增量 RSS (`deltaMib`: `230.3 MiB`) 与整机 Lino+WebKit 总 RSS (`mib`: `590.1 MiB`)。
> - **并发驱逐**：本机为 8 GiB 内存，Lino 的防 OOM 保护 `AgentActivityTracker.maxLiveAgentWebViews = 4` 在高并发下触发少量回收，导致 4-worker 第 3 批丢 4/192、8-worker 30s 压测丢 14/3,452（失败记录均原样保留在 JSONL 中）。

## 独立验证（无需启动浏览器）

只需 Python 3 + Pillow，即可独立校验全部 58 张未修改 1280×720 PNG（Lino 29 张 + Chrome 29 张）的尺寸与 4 点 RGB 像素，并从 `evidence/*.jsonl` 重新计算 `results.json` 与 `results.csv`：

```sh
python3 docs/benchmarks/browser-benchmark/verify.py
```

## 本地重跑实测

1. 克隆上游基准仓库并安装依赖：
   ```sh
   git clone --depth 1 https://github.com/Atharvsinh-codez/browser-benchmark.git /tmp/browser-benchmark
   cd /tmp/browser-benchmark && npm install --no-save pngjs
   ```
2. 启动已启用 **Settings → Agent** 的 Lino Browser，将本目录的 [run-lino-benchmark.mjs](run-lino-benchmark.mjs) 复制到 `/tmp/browser-benchmark/` 并运行：
   ```sh
   node run-lino-benchmark.mjs
   ```

## 目录内容

```text
README.md                 本说明
verify.py                 独立 PNG 像素校验与评分重算脚本
run-lino-benchmark.mjs    Lino 原生 UDS 基准运行脚本（零绕过）
results.json / .csv       汇总指标
evidence/
  single.jsonl            5 轮单会话任务延迟与内存快照（Lino + Chrome）
  load.jsonl              1-worker / 4-worker 突发吞吐原始记录
  film.jsonl              24 帧连续截图时序记录
  soak.jsonl              8-worker 30s 持续压测全部请求记录
  lino-0..4.png           Lino 5 轮单帧原生 PNG 原始截图
  lino/00..23.png         Lino 24 帧序列原生 PNG 原始截图
  chrome-0..4.png         同机 Chrome 5 轮单帧 PNG 原始截图
  chrome/00..23.png       同机 Chrome 24 帧序列 PNG 原始截图
```
