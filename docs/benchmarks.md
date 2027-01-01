# Benchmarks: `slack-blood` vs `slackcli`

This document compares local CLI performance, binary footprint, and peak resident memory between:

- **`slack-blood`**: Native Blood `0.0.29` release binary (`blood build --release -o bin/slack-blood`)
- **`slackcli`**: Upstream [`shaharia-lab/slackcli`](https://github.com/shaharia-lab/slackcli) `0.21.1` compiled standalone binary via Bun `1.5.0` (`bun run scripts/build.ts`, which runs `bun build --compile --minify --bytecode`)

All benchmarks are **100% offline and synthetic** using empty temporary config directories (`SLACK_BLOOD_CONFIG_DIR` / `SLACKCLI_CONFIG_DIR`). No Slack workspace credentials, tokens, or private data are touched.

---

## Environment

- **Hardware:** Apple M3 Max
- **OS / Arch:** macOS (`Darwin arm64`)
- **Blood toolchain:** `blood 0.0.29` (`#c8e66b85`)
- **Bun toolchain:** `bun 1.5.0` (`9749a871a`)
- **Upstream `slackcli`:** `v0.21.1`
- **Methodology:**
  - Latency: 3 warmup runs + 30 timed runs per command (`time.perf_counter()`), reporting median and p95.
  - Peak RSS memory: median of 10 runs via macOS `/usr/bin/time -l` (`maximum resident set size`, reported in bytes and converted to MiB).

---

## Results

### 1. Standalone Binary Footprint

| Binary | Size (MiB) | Exact Bytes | Ratio |
|---|---:|---:|---:|
| `slack-blood` (`blood build --release`) | **6.03 MiB** | 6,318,184 B | **23.2x smaller** |
| `slackcli` (`bun build --compile --minify --bytecode`) | 139.55 MiB | 146,332,626 B | 1.0x |

### 2. End-to-End CLI Latency (30 runs, empty temp config dir)

| Command | `slack-blood` median (p95) | `slackcli` median (p95) | Speedup |
|---|---:|---:|---:|
| `--version` | **6.45 ms** (7.78 ms) | 28.82 ms (32.05 ms) | **4.47x** |
| `--help` | **5.60 ms** (7.07 ms) | 28.02 ms (30.54 ms) | **5.01x** |
| `conversations unread --help` | **5.81 ms** (7.15 ms) | 28.70 ms (31.88 ms) | **4.94x** |
| `auth list --json` (empty config) | **6.45 ms** (7.02 ms) | 28.86 ms (32.97 ms) | **4.48x** |
| `conversations list --fields id` (fail-fast exit 1) | **5.65 ms** (7.78 ms) | 29.32 ms (33.01 ms) | **5.19x** |
| `conversations list --json --fields id,,name` (fail-fast JSON error) | **5.64 ms** (6.55 ms) | 31.15 ms (35.44 ms) | **5.53x** |

### 3. Peak Resident Memory (10 runs via `/usr/bin/time -l`)

| Command | `slack-blood` peak RSS | `slackcli` peak RSS | Reduction |
|---|---:|---:|---:|
| `--version` | **2.84 MiB** | 46.84 MiB | **16.47x lower** |
| `--help` | **2.98 MiB** | 48.73 MiB | **16.33x lower** |
| `conversations unread --help` | **3.06 MiB** | 48.12 MiB | **15.71x lower** |
| `auth list --json` (empty config) | **3.12 MiB** | 47.78 MiB | **15.29x lower** |
| `conversations list --fields id` (fail-fast) | **3.50 MiB** | 49.65 MiB | **14.19x lower** |
| `conversations list --json --fields id,,name` (fail-fast) | **3.66 MiB** | 49.54 MiB | **13.55x lower** |

### 4. `slack-blood` Agent-Specific Operations (No `slackcli` Equivalent)

| Operation | Median | p95 | Peak RSS |
|---|---:|---:|---:|
| `slack-blood guide overview` | **5.91 ms** | 6.93 ms | 2.94 MiB |
| `slack-blood mcp` (`initialize` + `notifications/initialized` + `tools/list` for 30 tools) | **5.28 ms** | 5.98 ms | — |

---

## Interpretation

- **Why `slack-blood` starts 4.5x–5.5x faster and uses ~15x less RAM:** `slack-blood` compiles directly to native machine code via LLVM with no embedded JavaScript engine (Bun's standalone executable embeds JavaScriptCore + runtime, explaining both the 140 MiB binary size and ~48 MiB baseline RSS).
- **Network-bound live API calls:** When executing single Slack Web API calls, TLS + network RTT (~150–400 ms) dominates total wall-clock time for both tools. For multi-call agent workflows (such as repeated `conversations unread`, channel/user target lookups, or MCP sessions):
  - `slack-blood mcp` eliminates per-call process spawn overhead completely after the ~5 ms startup.
  - `conversations unread --messages` pre-filters `client.counts` buckets by `--types`, selects top `max_conversations` before calling `conversations.info`, reuses embedded `msg.user_profile` blocks, and caches resolved channels/users in `cache.json` (900s TTL), avoiding dozens of redundant Slack API calls on large workspaces.
  - `--stream` NDJSON flushes each unread channel as soon as it arrives instead of blocking until the entire batch completes.

---

## Reproducing Locally

```bash
# 1. Build slack-blood release binary
blood build --release -o bin/slack-blood

# 2. Build upstream slackcli standalone binary (in a separate clone)
git clone https://github.com/shaharia-lab/slackcli /tmp/slackcli-upstream
(cd /tmp/slackcli-upstream && bun install --frozen-lockfile && bun run scripts/build.ts --outfile=/tmp/slackcli-bench-bin)

# 3. Compare startup latency and peak RSS with empty temporary config dirs
python3 - <<'PY'
import os, re, statistics, subprocess, tempfile, time

BLOOD_BIN = os.path.abspath("bin/slack-blood")
SLACKCLI_BIN = "/tmp/slackcli-bench-bin"

def bench_latency(cmd, env, expected_rc, warmup=3, runs=30):
    for _ in range(warmup):
        assert subprocess.run(cmd, env=env, capture_output=True).returncode == expected_rc
    times = []
    for _ in range(runs):
        t0 = time.perf_counter()
        assert subprocess.run(cmd, env=env, capture_output=True).returncode == expected_rc
        times.append((time.perf_counter() - t0) * 1000.0)
    times.sort()
    return statistics.median(times), times[min(len(times)-1, int(len(times)*0.95))]

def bench_rss_mb(cmd, env, expected_rc, runs=10):
    vals = []
    for _ in range(runs):
        r = subprocess.run(["/usr/bin/time", "-l", *cmd], env=env, capture_output=True, text=True)
        assert r.returncode == expected_rc
        m = re.search(r"(\d+)\s+maximum resident set size", r.stderr)
        vals.append(int(m.group(1)) / (1024.0 * 1024.0))
    return statistics.median(vals)

with tempfile.TemporaryDirectory() as tb, tempfile.TemporaryDirectory() as tc:
    eb = {"PATH": os.environ["PATH"], "HOME": tb, "SLACK_BLOOD_CONFIG_DIR": tb}
    ec = {"PATH": os.environ["PATH"], "HOME": tc, "SLACKCLI_CONFIG_DIR": tc}
    for args, rc in [
        (["--version"], 0),
        (["--help"], 0),
        (["auth", "list", "--json"], 0),
        (["conversations", "list", "--json", "--fields", "id,,name"], 1),
    ]:
        bm, bp95 = bench_latency([BLOOD_BIN, *args], eb, rc)
        cm, cp95 = bench_latency([SLACKCLI_BIN, *args], ec, rc)
        br = bench_rss_mb([BLOOD_BIN, *args], eb, rc)
        cr = bench_rss_mb([SLACKCLI_BIN, *args], ec, rc)
        print(f"{' '.join(args)}: blood={bm:.2f}ms ({br:.2f}MiB) vs slackcli={cm:.2f}ms ({cr:.2f}MiB)")
PY
```
