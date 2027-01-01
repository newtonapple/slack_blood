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
| `slack-blood mcp` (`initialize` + `notifications/initialized` + `tools/list` for 30 tools) | **5.28 ms** | 5.98 ms | — |

---

## Live Read-Only Slack API Comparison

Measured against a live Enterprise Grid Slack workspace (browser auth, strictly read-only endpoints; zero writes). To eliminate network drift bias, runs were **interleaved** (`slack-blood`, `slackcli`, `slack-blood`, `slackcli`, ...). Both CLIs ran with ephemeral isolated temporary `file`-backend config directories (`0700`/`0600`) for backend parity, with `SLACKCLI_LOG_LEVEL=off`, `SLACKCLI_NO_UPDATE_NOTIFIER=1`, and `SLACK_BLOOD_AUTO_REFRESH=0`.

### 5. Single-Request Read-Only Commands (1 warmup + 5 interleaved runs)

| Command | `slack-blood` median (RSS) | `slackcli` median (RSS) | Speed Ratio | RSS Reduction | JSON Bytes (`blood` / `cli`) |
|---|---:|---:|---:|---:|---:|
| `auth whoami --json` | 374.8 ms (**17.94 MiB**) | **327.9 ms** (53.41 MiB) | 0.87x | **2.98x lower** | 213 B / 213 B |
| `users info <self> --json` | 526.1 ms (**18.22 MiB**) | **321.0 ms** (53.70 MiB) | 0.61x | **2.95x lower** | 4,277 B / 3,923 B |
| `users list --limit 25 --json` | 619.4 ms (**20.80 MiB**) | **455.3 ms** (55.84 MiB) | 0.74x | **2.68x lower** | 57,876 B / 5,458 B |
| `users list --limit 25 --json --fields id,name,real_name` | 661.7 ms (**20.70 MiB**) | **427.8 ms** (55.61 MiB) | 0.65x | **2.69x lower** | **1,929 B** / 2,497 B |
| `conversations history`/`read <ch> --limit 20 --json` | 525.5 ms (**18.44 MiB**) | **519.7 ms** (54.00 MiB) | 0.99x | **2.93x lower** | 6,283 B / 4,120 B |
| `conversations history`/`read <ch> --limit 20 --json --fields ts,user,text` | 524.9 ms (**18.44 MiB**) | **523.1 ms** (54.02 MiB) | 1.00x | **2.93x lower** | **767 B** / 806 B |
| `search messages --from <user> --limit 10 --json` | 509.1 ms (**18.41 MiB**) | **366.6 ms** (53.94 MiB) | 0.72x | **2.93x lower** | 23,100 B / 23,100 B |
| `search messages --from <user> --limit 10 --json --fields ts,channel.name,text` | 422.0 ms (**18.52 MiB**) | **308.0 ms** (53.80 MiB) | 0.73x | **2.90x lower** | 4,390 B / 4,390 B |
| `search people <query> --limit 5 --json` (3 runs) | 404.4 ms (**18.39 MiB**) | **261.3 ms** (53.50 MiB) | 0.65x | **2.91x lower** | 3,578 B / 3,578 B |
| `search channels <query> --limit 5 --json` (3 runs) | 426.1 ms (**18.11 MiB**) | **294.8 ms** (53.64 MiB) | 0.69x | **2.96x lower** | 2,394 B / 2,394 B |
| `messages list-drafts --json` | 539.9 ms (**19.03 MiB**) | **346.8 ms** (54.34 MiB) | 0.64x | **2.86x lower** | 18,728 B / 18,728 B |

### 6. Multi-Call Read-Only Workflows (`conversations unread`, 1 warmup + 3 interleaved runs)

| Command | `slack-blood` median (RSS) | `slackcli` median (RSS) | Speedup | RSS Reduction | JSON Bytes (`blood` / `cli`) |
|---|---:|---:|---:|---:|---:|
| `conversations unread --types dms --json` | **398.8 ms** (18.50 MiB) | 13,666.8 ms (55.06 MiB) | **34.3x faster** | **2.98x lower** | 97 B / 97 B |
| `conversations unread --types dms --messages --max-conversations 5 --limit 5 --json` | **521.3 ms** (18.69 MiB) | 13,716.2 ms (54.64 MiB) | **26.3x faster** | **2.92x lower** | 178 B / 129 B |
| `conversations unread --messages --max-conversations 5 --limit 5 --json` (cold cache) | **4,433.7 ms** (19.58 MiB) | 16,937.7 ms (55.12 MiB) | **3.82x faster** | **2.82x lower** | **69,419 B** / 246,024 B (**3.54x smaller**) |
| `conversations unread --messages --max-conversations 5 --limit 5 --json` (warm cache) | **1,448.9 ms** (19.55 MiB) | 16,880.8 ms (56.39 MiB) | **11.65x faster** | **2.88x lower** | **69,101 B** / 246,024 B (**3.56x smaller**) |

### 7. Live `slack-blood` Agent Workflows (Streaming, Persistent MCP, Keychain, & Auto-Refresh)

| Operation | Measured Result | Notes |
|---|---:|---|
| `conversations unread --messages --max-conversations 5 --limit 5 --stream --json` (warm) | **589.7 ms TTFE** / 1,373.7 ms total (6 NDJSON lines) | **28.6x faster time-to-first-channel** vs `slackcli` (16.88 s before first byte) |
| 3-call sequence (`auth whoami` + `users info` + `search messages --fields`) | **705.3 ms** (`slack-blood mcp`) vs 723.6 ms (`slackcli` 3x CLI) vs 1,141.6 ms (`slack-blood` 3x CLI) | Persistent MCP pays TLS root-store and connection setup once (**1.62x faster** than 3 CLI spawns; beats 3x `slackcli`) |
| 4-call sequence (`whoami` + `users info` + `search messages --fields` + `unread --types dms`) | **925.7 ms** (**19.94 MiB** RSS) via `slack-blood mcp` vs 1,453.3 ms (`slack-blood` 4x CLI) vs 14,369.6 ms (`slackcli` 4x CLI) | **15.5x faster** than 4x `slackcli` invocations in a single ~20 MiB process (~184 ms per warm Slack API call) |
| `auth whoami --json` on macOS Keychain vs `file` backend | 421.8 ms (18.50 MiB) vs 374.8 ms (17.94 MiB) | +47 ms overhead for `/usr/bin/security` Keychain reads |
| Live `--headless=new` auto-refresh on expired HTTP 403 browser session | **5,462.4 ms** end-to-end (`status: "ok"`) | Silently re-captured fresh tokens into Keychain with no browser window, then succeeded on retry |
| Additional live `slack-blood` read-only commands | `team info --json`: 367.0 ms (1,315 B); `files list --limit 5 --json`: 403.4 ms (47,261 B) | Both succeeded with exit 0 |

---

## Interpretation

- **Why `slack-blood` starts 4.5x–5.5x faster and uses ~15x less RAM offline (and ~3x less RAM live):** `slack-blood` compiles directly to native machine code via LLVM with no embedded JavaScript engine. Even during live HTTPS calls, peak RSS stays around **18–20 MiB** vs **53–56 MiB** for Bun-compiled `slackcli`.
- **Why single-shot CLI HTTPS calls are ~50–190 ms slower in `slack-blood`, and why `slack-blood mcp` erases that gap:**
  1. Each fresh `slack-blood` CLI process loads macOS system TLS root certificates (`std.sys.TlsRoots`, adding ~15 MiB RSS over the 3 MiB offline baseline and ~50–100 ms cold TLS setup), whereas Bun embeds Mozilla CA certificates inside its 140 MiB binary.
  2. `src/main.blood` currently uses `http.Client.Host` without stacking `http.Client.Decompress(...)`, so responses arrive uncompressed over the wire (noticeable on larger payloads like `users.list`, `drafts.list`, and `search.messages`).
  3. `users list` fetches `limit=200` per Slack page and emits full raw Slack user objects (`57.9 KB` vs `slackcli`'s projected `5.5 KB`); passing `--fields` trims it to `1.9 KB`.
  4. In a persistent **`slack-blood mcp`** session, root-store loading and TLS handshakes happen once, bringing warm per-call latency down to **~184 ms** in a single **19.9 MiB** process (beating 3x `slackcli` CLI calls at 705 ms vs 724 ms).
- **Why `slack-blood` wins by 3.8x–34x on multi-call `conversations unread` workloads:**
  - Pre-filtering `client.counts` buckets by `--types` avoids resolving unrelated unread channels (`399 ms` vs `13.67 s` for `--types dms`).
  - Selecting top `max_conversations` before calling `conversations.info`, reusing embedded `msg.user_profile` blocks, compacting unread message JSON (`69 KB` vs `246 KB`, **3.5x smaller** for LLM context windows), and caching resolved channels/users in `cache.json` (900s TTL) drops full `--messages` latency to **4.43 s cold** and **1.45 s warm** (vs **16.88 s** in `slackcli`).
  - `--stream` NDJSON emits the first unread channel in **590 ms** instead of blocking until the entire batch finishes.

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
