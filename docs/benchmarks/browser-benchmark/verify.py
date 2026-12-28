#!/usr/bin/env python3
"""Independently verify saved PNG screenshots and recompute benchmark summaries.

Uses the exact pixel-check coordinates and scoring formulas from:
https://github.com/Atharvsinh-codez/browser-benchmark (validate.py & analyze.py)
"""
import csv
import json
import math
import statistics as st
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent
EVIDENCE = HERE / "evidence"

# Upstream reference cohort denominators (Ubuntu 24.04, 4 vCPU AMD EPYC, 11 setups)
# Lightpanda 4-worker rate = 170.23993190402723 pages/s
# Blood Browser median PSS = 66.388671875 MiB
UPSTREAM_REF_MAX_RATE4 = 170.23993190402723
UPSTREAM_REF_MIN_MEM = 66.388671875


def validate_png(path: Path, t: int) -> bool:
    if not path.exists():
        return False
    im = Image.open(path).convert("RGB")
    if im.size != (1280, 720):
        return False
    checks = [
        (20, 20, (21, 43, 56)),
        (70 + t * 48, 304, (238, 101, 55)),
        (1100 if t == 9 else 500, 365, (20, 133, 117)),
        (72 if t == 23 else 1180, 236, (231, 238, 236)),
    ]
    for x, y, target in checks:
        if max(abs(a - b) for a, b in zip(im.getpixel((x, y)), target)) > 12:
            return False
    return True


def load_jsonl(name: str):
    return [json.loads(line) for line in (EVIDENCE / f"{name}.jsonl").read_text().splitlines() if line.strip()]


def quant(items, field="ms", p=None):
    vals = sorted(x[field] for x in items if x.get("ok", True) and x.get(field) is not None)
    if not vals:
        return None
    return vals[math.ceil(len(vals) * p) - 1] if p else st.median(vals)


def main():
    singles = load_jsonl("single")
    loads = load_jsonl("load")
    films = load_jsonl("film")
    soaks = load_jsonl("soak")

    meta = {
        "lino": ("Lino Browser", "1.7.0 (commit 6d87bd3, Release)", "Native UDS (agent.sock)"),
        "chrome": ("Google Chrome", "159.0.8154.113", "Puppeteer headless shell (M1 baseline)"),
    }

    png_checked = 0
    rows = []
    for key, (name, version, driver) in meta.items():
        d = {"key": key, "name": name, "version": version, "driver": driver}
        tasks = {k: [x for x in singles if x["key"] == key and x["task"] == k] for k in ("cold", "book", "dom", "api", "click", "png")}
        coverage = 0.0
        for k, items in tasks.items():
            expected_len = 25 if k == "book" else 5
            assert len(items) == expected_len, f"{key}/{k}: expected {expected_len}, got {len(items)}"
            assert len({(x["r"], x.get("id")) for x in items}) == len(items)
            if k == "png":
                for x in items:
                    p = EVIDENCE / f"{key}-{x['r']}.png"
                    assert validate_png(p, x["r"]) == x["ok"], f"PNG validation mismatch: {p}"
                    png_checked += 1
            d[k] = quant(items)
            d[f"{k}Pass"] = sum(1 for x in items if x["ok"])
            if k != "cold":
                coverage += 10.0 * d[f"{k}Pass"] / len(items)

        d["bookP95"] = quant(tasks["book"], p=0.95)
        d["memTotalMiB"] = st.median(x["mib"] for x in tasks["dom"])
        deltas = [x["deltaMib"] for x in tasks["dom"] if "deltaMib" in x]
        d["memDeltaMiB"] = st.median(deltas) if deltas else d["memTotalMiB"]

        for n in (1, 4):
            trials = [x for x in loads if x["key"] == key and x["n"] == n]
            assert {x["r"] for x in trials} == {0, 1, 2} and len(trials) == 3
            jobs = [j for x in trials for j in x["jobs"]]
            assert len(jobs) == n * 48 and len({x["id"] for x in jobs}) == len(jobs)
            assert all(sum(1 for j in x["jobs"] if j["ok"]) == x["valid"] for x in trials)
            speeds = [x["valid"] * 1000.0 / x["ms"] for x in trials]
            d[f"rate{n}"] = st.median(speeds)
            d[f"low{n}"] = min(speeds)
            d[f"high{n}"] = max(speeds)
            d[f"valid{n}"] = sum(1 for j in jobs if j["ok"])
            d[f"p50w{n}"] = quant(jobs)
            d[f"p95w{n}"] = quant(jobs, p=0.95)

        (film,) = [f for f in films if f["key"] == key]
        assert len(film["frames"]) == 24
        valid_frames = 0
        for fr in film["frames"]:
            p = EVIDENCE / key / f"{fr['t']:02d}.png"
            ok = validate_png(p, fr["t"])
            assert ok == fr["ok"], f"Film frame mismatch: {p}"
            png_checked += 1
            if ok:
                valid_frames += 1
        d["frames"] = valid_frames
        d["filmMs"] = film["ms"]
        d["frameMs"] = quant(film["frames"])
        d["coverage"] = coverage + 10.0 * valid_frames / 24.0

        (soak,) = [s for s in soaks if s["key"] == key]
        jobs = soak["jobs"]
        assert len({x["id"] for x in jobs}) == len(jobs)
        assert soak["valid"] == sum(1 for j in jobs if j["ok"])
        d["valid8"] = soak["valid"]
        d["jobs8"] = len(jobs)
        d["rate8"] = 1000.0 * soak["valid"] / soak["ms"]
        d["p50w8"] = quant(jobs)
        d["p95w8"] = quant(jobs, p=0.95)
        rows.append(d)

    # Same-machine M1 cohort scores
    max_r4 = max(r["rate4"] for r in rows)
    min_mem_delta = min(r["memDeltaMiB"] for r in rows)
    min_mem_total = min(r["memTotalMiB"] for r in rows)

    for r in rows:
        r["scoreM1DeltaRSS"] = r["coverage"] + 25.0 * r["rate4"] / max_r4 + 15.0 * min_mem_delta / r["memDeltaMiB"]
        r["scoreM1TotalRSS"] = r["coverage"] + 25.0 * r["rate4"] / max_r4 + 15.0 * min_mem_total / r["memTotalMiB"]
        r["scoreUpstreamRefDelta"] = r["coverage"] + 25.0 * r["rate4"] / UPSTREAM_REF_MAX_RATE4 + 15.0 * UPSTREAM_REF_MIN_MEM / r["memDeltaMiB"]
        r["scoreUpstreamRefTotal"] = r["coverage"] + 25.0 * r["rate4"] / UPSTREAM_REF_MAX_RATE4 + 15.0 * UPSTREAM_REF_MIN_MEM / r["memTotalMiB"]

    # Write results.json and results.csv
    (HERE / "results.json").write_text(json.dumps(rows, indent=2) + "\n", encoding="utf-8")
    with (HERE / "results.csv").open("w", newline="", encoding="utf-8") as fp:
        w = csv.DictWriter(fp, fieldnames=list(rows[0].keys()))
        w.writeheader()
        for r in rows:
            w.writerow({k: round(v, 4) if isinstance(v, float) else v for k, v in r.items()})

    print(f"Verified {png_checked} PNG captures (all 1280x720 + 4-point RGB checks passed).")
    for r in rows:
        print(
            f"- {r['name']}: coverage={r['coverage']:.1f}/60, "
            f"book={r['book']:.2f}ms, dom={r['dom']:.1f}ms, api={r['api']:.1f}ms, "
            f"click={r['click']:.1f}ms, png={r['png']:.1f}ms, film={r['frames']}/24 ({r['filmMs']:.1f}ms), "
            f"1w={r['rate1']:.1f}, 4w={r['rate4']:.1f}, 8w={r['rate8']:.1f} p/s, "
            f"mem={r['memDeltaMiB']:.1f} MiB delta ({r['memTotalMiB']:.1f} MiB total), "
            f"M1_score={r['scoreM1DeltaRSS']:.2f}, upstream_ref_score={r['scoreUpstreamRefDelta']:.2f}"
        )


if __name__ == "__main__":
    main()
