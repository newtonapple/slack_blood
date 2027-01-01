# Benchmarks: `slack-blood` vs `slackcli`

This document compares local CLI performance, binary footprint, and peak resident memory between:

- **`slack-blood`**: Native Blood `0.0.29` release binary (`blood build --release -o bin/slack-blood`)
- **`slackcli`**: Upstream [`shaharia-lab/slackcli`](https://github.com/shaharia-lab/slackcli) `0.21.1` compiled standalone binary via Bun `1.5.0` (`bun run scripts/build.ts`, which runs `bun build --compile --minify --bytecode`)

All offline benchmarks use empty temporary config directories (`SLACK_BLOOD_CONFIG_DIR` / `HOME`). The live read-only API comparison below was run against an Enterprise Grid Slack workspace using ephemeral isolated temporary `file`-backend config directories (`0700`/`0600`, deleted after the run), with zero workspace identifiers, user data, or message contents recorded.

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

### 4. `slack-blood` Offline Agent Operations (No `slackcli` Equivalent)

| Operation | Median | p95 | Peak RSS |
|---|---:|---:|---:|
| `slack-blood guide overview` | **5.91 ms** | 6.93 ms | 2.94 MiB |
| `slack-blood mcp` (`initialize` + `notifications/initialized` + `tools/list` for 31 tools) | **5.28 ms** | 5.98 ms | — |

---

## Live Read-Only Slack API Comparison

Measured against a live Enterprise Grid Slack workspace (browser auth, strictly read-only endpoints; zero writes). To eliminate network drift bias, runs were **interleaved** (`slack-blood`, `slackcli`, `slack-blood`, `slackcli`, ...). Both CLIs ran with ephemeral isolated temporary `file`-backend config directories (`0700`/`0600`) for backend parity, with `SLACKCLI_LOG_LEVEL=off`, `SLACKCLI_NO_UPDATE_NOTIFIER=1`, and `SLACK_BLOOD_AUTO_REFRESH=0`.

### 5. Single-Request Read-Only Commands (1 warmup + 5 interleaved runs)

| Command | `slack-blood` median (Peak RSS) | `slackcli` median (Peak RSS) | Speedup | RSS Reduction | JSON Bytes (`blood` / `cli`) |
|---|---:|---:|---:|---:|---:|
| `auth whoami --json` | **201.2 ms** (**13.98 MiB**) | 229.6 ms (53.45 MiB) | **1.14x faster** | **3.82x lower** | 213 B / 213 B |
| `users info <self> --json` | **200.2 ms** (**14.27 MiB**) | 237.2 ms (53.56 MiB) | **1.18x faster** | **3.75x lower** | 4,277 B / 3,923 B |
| `users list --limit 25 --json` | **238.7 ms** (**14.89 MiB**) | 360.0 ms (55.27 MiB) | **1.51x faster** | **3.71x lower** | 57,876 B / 5,458 B |
| `users list --limit 25 --json --fields id,name,real_name` | **232.0 ms** (**14.94 MiB**) | 374.6 ms (55.55 MiB) | **1.61x faster** | **3.72x lower** | **1,929 B** / 2,497 B |
| `conversations history`/`read <ch> --limit 20 --json` | **222.9 ms** (**14.28 MiB**) | 401.9 ms (53.88 MiB) | **1.80x faster** | **3.77x lower** | 6,282 B / 4,118 B |
| `conversations history`/`read <ch> --limit 20 --json --fields ts,user,text` | **221.9 ms** (**14.33 MiB**) | 382.8 ms (54.09 MiB) | **1.72x faster** | **3.77x lower** | **767 B** / 806 B |
| `search messages --from <user> --limit 10 --json` | **274.6 ms** (**14.31 MiB**) | 287.8 ms (54.28 MiB) | **1.05x faster** | **3.79x lower** | 23,098 B / 23,098 B |
| `search messages --from <user> --limit 10 --json --fields ts,channel.name,text` | **252.0 ms** (**14.45 MiB**) | 292.5 ms (54.00 MiB) | **1.16x faster** | **3.74x lower** | 4,390 B / 4,390 B |
| `search people <query> --limit 5 --json` | **232.8 ms** (**14.11 MiB**) | 254.6 ms (53.70 MiB) | **1.09x faster** | **3.81x lower** | 3,578 B / 3,578 B |
| `search channels <query> --limit 5 --json` | **253.5 ms** (**14.11 MiB**) | 288.3 ms (53.69 MiB) | **1.14x faster** | **3.80x lower** | 2,394 B / 2,394 B |
| `messages list-drafts --json` | **256.7 ms** (**14.75 MiB**) | 297.0 ms (54.39 MiB) | **1.16x faster** | **3.69x lower** | 18,728 B / 18,728 B |

### 6. Multi-Call Read-Only Workflows (`conversations unread`, 1 warmup + 3 interleaved runs)

| Command | `slack-blood` median (Peak RSS) | `slackcli` median (Peak RSS) | Speedup | RSS Reduction | JSON Bytes (`blood` / `cli`) |
|---|---:|---:|---:|---:|---:|
| `conversations unread --types dms --json` | **260.9 ms** (**14.53 MiB**) | 13,675.1 ms (54.91 MiB) | **52.4x faster** | **3.78x lower** | 97 B / 97 B |
| `conversations unread --types dms --messages --max-conversations 5 --limit 5 --json` | **250.3 ms** (**14.59 MiB**) | 13,680.4 ms (56.33 MiB) | **54.7x faster** | **3.86x lower** | 178 B / 129 B |
| `conversations unread --messages --max-conversations 5 --limit 5 --json` (cold cache) | **4,225.0 ms** (**15.39 MiB**) | 16,885.7 ms (55.66 MiB) | **4.00x faster** | **3.62x lower** | **69,418 B** / 246,024 B (**3.54x smaller**) |
| `conversations unread --messages --max-conversations 5 --limit 5 --json` (warm cache) | **1,204.1 ms** (**15.23 MiB**) | 16,906.1 ms (55.22 MiB) | **14.0x faster** | **3.63x lower** | **69,099 B** / 246,024 B (**3.56x smaller**) |

### 7. Live `slack-blood` Agent Workflows (Streaming, Persistent MCP, Keychain, & Auto-Refresh)

| Operation | Measured Result | Peak RSS | Notes |
|---|---:|---:|---|
| `conversations unread --messages --max-conversations 5 --limit 5 --stream --json` (warm) | **351.2 ms TTFE** / 1,179.9 ms total | ~15.2 MiB | **48.1x faster time-to-first-channel** vs `slackcli` (16.91 s before first byte) |
| 3-call sequence (`auth whoami` + `users info` + `search messages --fields`) | **594.0 ms** (`mcp`) / **632.0 ms** (`blood` 3x CLI) vs 757.8 ms (`slackcli` 3x CLI) | **15.22 MiB** (`mcp`) | Both CLI (**1.20x**) and persistent MCP (**1.28x**) beat 3x `slackcli` |
| 4-call sequence (+ `unread --types dms`) | **782.0 ms** (`mcp`) / **844.2 ms** (`blood` 4x CLI) vs 14,415.9 ms (`slackcli` 4x CLI) | **15.59 MiB** (`mcp`) | **18.4x faster** via `mcp` (**17.1x** via CLI) in a single ~15.6 MiB process |
| `auth whoami --json` on macOS Keychain vs `file` backend | 271.2 ms (Keychain) vs 201.2 ms (`file`) | **14.05 MiB** | +70 ms overhead for `/usr/bin/security` Keychain reads |
| Live `--headless=new` auto-refresh on expired HTTP 403 browser session | **4,578.1 ms** end-to-end (`status: "ok"`) | — | Silently re-captured fresh tokens into Keychain with no browser window, then succeeded on retry |
| Additional live `slack-blood` read-only commands | `team info --json`: 208.4 ms (1,315 B); `files list --limit 5 --json`: 236.9 ms (47,261 B) | **14.16 / 14.31 MiB** | Both succeeded with exit 0 |

---

## Interpretation

- **Why `slack-blood` is faster across all 15 live benchmarks and uses 3.6–3.9x less RAM live (13.5–16.5x offline):**
  1. **Native LLVM binary, zero JS VM:** `slack-blood` starts in ~5.6 ms with ~3 MiB RSS offline and stays at **14.0–15.6 MiB** during live HTTPS calls vs **53.5–56.3 MiB** for Bun-compiled `slackcli`.
  2. **Fast PEM TLS roots (`FastTlsRoots`, `src/tls_roots.blood`):** Blood's default `std.sys.TlsRoots.Live` queries macOS `Security.framework`, adding ~191 ms and ~4–5 MiB RSS on every cold CLI process. `FastTlsRoots` reads `/etc/ssl/cert.pem` (or `SSL_CERT_FILE`, falling back to `std.sys.TlsRoots.Live`, with `SLACK_BLOOD_TLS_ROOTS=system` opt-in) in `< 1 ms`.
  3. **Automatic HTTP compression (`http.Client.Decompress` in `src/main.blood`):** Advertises `Accept-Encoding` and decompresses Slack responses transparently up to 50 MiB, cutting transfer and JSON decode time on larger responses (`users.list`, `drafts.list`, `search.messages`, `unread --messages`).
  4. **Right-sized `users.list` pages (`users_list_page_limit` in `src/workflows.blood`) and non-blocking cache writes (`RenameOnly` + skip-if-fresh in `src/targets.blood`):** `--limit 25 --status all` fetches 25 users instead of 200 (8x less Slack payload), and `cache.json` uses atomic `0600` `RenameOnly` writes (skipping rewrites when entries are unchanged and < half TTL) instead of stalling on `F_FULLFSYNC`.
  5. **Persistent MCP (`slack-blood mcp`) & multi-call `unread` optimizations:** `mcp` keeps TLS connections warm across tool calls; `conversations unread` pre-filters `client.counts` buckets by `--types` (**52–55x faster** on `--types dms`), pre-selects top `max_conversations`, reuses `msg.user_profile`, compacts unread payloads (**3.5x smaller** for LLM context windows), caches resolved IDs in `cache.json` (**14.0x faster** warm, **4.0x** cold), and streams first events in **351 ms** with `--stream`.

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
