# slack 🩸

A native [Blood](https://blood-lang.org) CLI and 31-tool MCP stdio server for Slack, ported from [`shaharia-lab/slackcli`](https://github.com/shaharia-lab/slackcli).

`slack-blood` supports both standard Slack OAuth tokens (`xoxb-` / `xoxp-`) and browser session credentials (`xoxc-` / `xoxd-` + optional `dbd`), compiles to a single 6 MiB native binary, trims JSON payloads with `--fields`, streams unread messages and live watches as NDJSON, and embeds a built-in `slack-blood guide` so coding agents can read complete CLI/MCP docs directly from the binary.

> **Upstream attribution:** `slack-blood` is a clean-room Blood port of [`shaharia-lab/slackcli`](https://github.com/shaharia-lab/slackcli) (MIT License) with Blood's effect-typed service architecture, built-in MCP server, NDJSON streaming, live watch polling, and built-in guide topics.

---

## Features

- **Dual authentication:** Browser session capture via Chromium DevTools Protocol (`auth login-auto`) with SSO/2FA support, plus standard `xoxb-`/`xoxp-` app tokens (`auth login`) and ephemeral environment tokens (`SLACK_BLOOD_TOKEN` / `SLACK_BOT_TOKEN`).
- **Secure secret storage & automatic headless refresh:** Non-secret metadata in `workspaces.json`, secrets separated into atomic `0600` `secrets.json` or macOS Keychain (`--secret-backend keychain`), and automatic background `--headless=new` token refresh on HTTP 401/403 without popping a browser window.
- **Built-in 31-tool MCP stdio server (`slack-blood mcp` / `mcp --lazy`):** Supports MCP `2025-06-18`, `2025-11-25`, and `2026-07-28` (`server/discover`), tool `title`s, annotations, `structuredContent`, optional `--lazy` unlisted progressive discovery (`~1.5 KB` upfront vs `~25 KB`), shared rate limiter, lookup cache, `--fields` projection, redaction, and auto-refresh hooks.
- **`--fields` JSON field trimming:** Exact `slackcli`-compatible dot-path projection (`--fields ts,user,channel.name,profile.email`) across all 16 CLI read commands and all 16 MCP read tools while preserving response envelopes.
- **Streaming & live watch:** Immediate NDJSON `--stream` output on `conversations unread --messages` and `conversations history`, plus incremental `conversations watch` (and bounded `slack_conversations_watch` MCP tool).
- **Agent-readable CLI docs:** Built-in `slack-blood guide [topic|list]` (12 topics, plain text or `--json`), MCP `slack_guide` tool, and [skills/slack-blood/SKILL.md](skills/slack-blood/SKILL.md).
- **Browser-auth agent workflows:** Native Slack drafts (`draft`, `list-drafts`, `send-draft`, `delete-draft`), unread catch-up (`conversations unread --messages` with thread pagination), authenticated file downloads (`dbd_download_scope` + manual HTTPS redirect stripping), inline text file reads (`files read`), and 3-step external file uploads.

---

## Quick Start

### Prerequisites

- Blood `0.0.29+` (`blood` on `PATH`)
- For browser session auth (`auth login-auto`): Chrome, Chromium, Edge, or Brave installed locally (or set `SLACK_BLOOD_BROWSER`)

### Build

```bash
# Automatically installs Blood if missing, then builds bin/slack-blood
make build

# Run typecheck, offline tests, and linter
make verify

# Install release binary to OS-native user bin dir (~/.local/bin on macOS/Linux,
# $XDG_BIN_HOME on Linux if set, /usr/local/bin as root, %LOCALAPPDATA%\Programs\slack-blood
# on Windows; override with PREFIX=...)
# AND install SKILL.md globally via `skills` / `npx skills` (fallback: ~/.agents/skills/slack-blood)
make install

# Or install binary / skill separately:
make install-bin PREFIX=/custom/bin
make install-skill
# Remote skill install from GitHub:
npx skills add newtonapple/slack_blood -g
```

Or invoke `blood` directly:

```bash
blood check
blood test --skip-tag network
blood build --release -o bin/slack-blood
```

### Authenticate & Verify

```bash
# Recommended: browser session capture (handles SSO/2FA, enrolls signed-in workspaces)
# Use --secret-backend keychain on macOS to store tokens in macOS Keychain instead of secrets.json
./bin/slack-blood auth login-auto --workspace-url https://acme.slack.com --secret-backend keychain

# Or standard OAuth bot/user token
./bin/slack-blood auth login --token xoxb-... --workspace-name Acme --secret-backend keychain

# Verify active workspace identity
./bin/slack-blood auth list --json
./bin/slack-blood auth whoami --json
```

---

## How Authentication Is Defined

Full implementation details live in [docs/authentication.md](docs/authentication.md).

### 1. Auth Types (`src/types.blood`)

`slack-blood` defines two credential shapes (`WorkspaceCredentials`, always wrapped in `std.Redacted<str>` so secrets never appear in `Show`/logs/errors):

| Auth Type | Stored Secrets | Capabilities |
|---|---|---|
| **Browser** (`auth login-auto`) | `xoxc` token, `xoxd` (`d` cookie), optional `dbd` cookie + `dbd_download_scope`, `workspace_url`, `user_agent` | All read/write commands, search, native drafts, `conversations unread --messages`, `search channels`/`people` via `search.modules`, automatic headless token refresh |
| **Standard** (`auth login` or env token) | `token` (`xoxb-` bot or `xoxp-` user) + `token_type` | Standard Slack Web API endpoints (`xoxb-` bots cannot call `search.messages`; neither `xoxb-` nor `xoxp-` can use browser-only drafts or unread `--messages`) |

### 2. Metadata vs. Secret Storage (`src/workspaces.blood`, `src/secrets.blood`)

All configuration lives under `~/.config/slack-blood/` (`0700` permissions; override with `SLACK_BLOOD_CONFIG_DIR`):

- **`workspaces.json` (`0600`)** — Non-secret profile registry only (`workspace_id`, `workspace_name`, `profile`, `user_id`, `auth_type`, `token_type`, `workspace_url`, `user_agent`, `secret_backend`, `default_workspace`). Secrets are **never** written here.
- **Secret backends (`SecretStore` service):**
  - `file` (default): `~/.config/slack-blood/secrets.json`, atomically written via `replace_file_bytes_with_mode(..., 0o600)`.
  - `keychain` (macOS, `--secret-backend keychain`): macOS Keychain generic passwords under service name `slack-blood` with account keys `<profile>:token`, `<profile>:xoxc`, `<profile>:xoxd`, `<profile>:dbd`. Writes use `/usr/bin/security -i` over stdin so secrets never appear in process `argv`.
  - Switching a profile between `file` and `keychain` automatically deletes the old credentials from the previous backend (leaving `secrets.json` empty when all profiles move to Keychain).
- **Isolated Chromium profile:** `~/.config/slack-blood/browser-profile/` (`0700`, tagged with `.slack-blood-owned`), kept completely separate from your personal browser profiles.

### 3. Workspace Selection Precedence (`effective_selection`)

Every Slack command resolves credentials in strict 4-tier order:

1. `--workspace <selector>` (exact profile key -> unique `profile` -> unique `workspace_id` -> unique `workspace_name`; fails `invalid_input` if unknown or ambiguous)
2. `SLACK_BLOOD_WORKSPACE` environment variable (hard error if unknown or ambiguous)
3. Ephemeral environment token: `SLACK_BLOOD_TOKEN`, then `SLACK_BOT_TOKEN` (in-memory only, never persisted)
4. `default_workspace` from `workspaces.json`

### 4. Automatic Headless Token Refresh (`src/session_refresh.blood`)

When a stored browser profile receives HTTP `401` or `403` (`session_rejected: true`):

- In-process callers coalesce via `std.sync.SingleFlight`; cross-process callers serialize on a `0600` OS advisory `flock` (`~/.config/slack-blood/browser-profile.refresh.lock`).
- After acquiring the lock, `slack-blood` checks whether another process already refreshed the stored credentials and reuses them without spawning Chrome.
- Otherwise it spawns `slack-blood auth login-auto --headless --workspace-url <origin> --secret-backend <profile_backend> --json` using Chromium `--headless=new` (no visible browser window pops up, stdout/stderr isolated so MCP stays clean), preserves each profile's existing `secret_backend` (never downgrading `keychain` to `file`), and retries the failed request at most once.
- Disable with `SLACK_BLOOD_AUTO_REFRESH=0` (`false`/`off`/`no`). If your corporate SSO/IdP session itself expires and demands interactive 2FA, headless capture exits cleanly with `auth_failed` until you re-run `auth login-auto`.

### 5. Enterprise Grid Notes

- Org-level browser profiles (`E...`) can run `auth whoami`, `team info`, `search messages`, `search channels`, `search people`, `conversations unread`, `conversations history`/`thread`/`watch`, `messages`, `files`, and `users`.
- On some Enterprise Grid orgs, Slack blocks `conversations.list` with `enterprise_is_restricted` on org-level `E...` profiles; pass `--team <T...>` or target a child workspace profile (`--workspace <T...>`) instead.

---

## CLI Reference

Run `./bin/slack-blood guide` or `./bin/slack-blood <group> <cmd> --help` for authoritative usage.

### Built-in Guide

```bash
./bin/slack-blood guide                 # Compact overview cheat sheet
./bin/slack-blood guide list            # All 12 topics (--json supported)
./bin/slack-blood guide streaming       # Topic deep dive (auth, conversations, streaming, messages, files, users, search, fields, mcp, errors, recipes)
```

### Auth

```bash
slack-blood auth login --token <xoxb-|xoxp-> [--workspace-name NAME] [--profile KEY] [--secret-backend file|keychain] [--json]
slack-blood auth login-auto [--workspace-url https://acme.slack.com] [--headless] [--timeout 300] [--secret-backend file|keychain] [--json]
slack-blood auth whoami [--workspace SEL] [--json]
slack-blood auth list [--check] [--json]
slack-blood auth use <SEL> [--json]                  # alias: auth set-default
slack-blood auth remove <SEL> --yes [--json]
slack-blood auth logout [--keep-browser-session] [--json]
```

### Conversations, Streaming & Live Watch

Targets accept channel/DM IDs (`C...`, `G...`, `D...`), `#channel`, `@user`, `user@example.com`, or Slack URLs/permalinks.

```bash
slack-blood conversations list [--types public_channel,private_channel,mpim,im] [--limit 100] [--exclude-archived] [--cursor CUR] [--team T...] [--json --fields id,name]
slack-blood conversations history <CHANNEL> [--limit 100] [--oldest TS] [--latest TS] [--exclude-replies] [--exclude-self] [--stream] [--json --fields ts,user,text]
slack-blood conversations thread <CHANNEL|URL> [THREAD_TS] [--limit 100] [--oldest TS] [--latest TS] [--exclude-self] [--json --fields ts,user,text]
slack-blood conversations unread [--types channels,dms,groups] [--messages] [--max-conversations 10] [--limit 20] [--stream] [--json --fields channel.name,messages.text]
slack-blood conversations watch <CHANNEL|URL> [--thread-ts TS] [--interval 5] [--oldest TS] [--max-events N] [--max-polls N] [--exclude-replies] [--exclude-self] [--json --fields ts,user,text]
slack-blood conversations mark-read <CHANNEL|URL> [--ts TS] --yes [--json]
```

### Messages & Native Drafts

```bash
slack-blood messages get <CHANNEL|URL> [TS] [--json --fields ts,user,text]
slack-blood messages send <CHANNEL|@USER|URL> [-m TEXT] [--file PATH ...] [--json]
slack-blood messages reply <CHANNEL|URL> [THREAD_TS] [-m TEXT] [--file PATH ...] [--broadcast] [--json]
slack-blood messages edit <CHANNEL|URL> [TS] -m TEXT [--json]
slack-blood messages delete <CHANNEL|URL> [TS] --yes [--json]
slack-blood messages react <CHANNEL|URL> [TS] --emoji NAME [--json]
slack-blood messages unreact <CHANNEL|URL> [TS] --emoji NAME [--json]
slack-blood messages draft <CHANNEL|@USER|URL> -m TEXT [--thread-ts TS] [--json]     # browser auth
slack-blood messages list-drafts [--limit 20] [--json --fields draft_id,channel_id,text]
slack-blood messages send-draft <DRAFT_ID> --yes [--json]                            # browser auth
slack-blood messages delete-draft <DRAFT_ID> --yes [--json]                          # browser auth
```

### Files, Users, Team & Search

```bash
slack-blood files list [--channel CH] [--limit 20] [--page 1] [--json --fields id,name,mimetype]
slack-blood files info <FILE_ID|URL> [--json --fields id,name,title,size]
slack-blood files read <FILE_ID|URL> [--json --fields id,name,content]               # 10 MiB UTF-8 text cap
slack-blood files download <FILE_ID|URL> -o <PATH> [--json]                          # 50 MiB cap, 0600 atomic write
slack-blood files upload <PATH...> [--channel CH] [-m COMMENT] [--thread-ts TS] [--json]

slack-blood users list [--limit 200] [--status all|active|deactivated] [--json --fields id,name,real_name]
slack-blood users info <USER_ID|@HANDLE|EMAIL> [--json --fields id,name,profile.email]
slack-blood users whoami [--json]
slack-blood team info [--team T...] [--json --fields id,name,domain]

slack-blood search messages [QUERY] [--in CH] [--from USER] [--limit 20] [--page 1] [--sort timestamp|score] [--sort-dir desc|asc] [--json --fields ts,channel.name,text]
slack-blood search channels <QUERY> [--limit 20] [--team T...] [--json --fields id,name]
slack-blood search people <QUERY> [--limit 20] [--json --fields id,name,real_name]
```

### `--fields` Projection

Matches `slackcli` semantics:
- Comma-separated keys with dot paths for nested objects and arrays (`--fields ts,user,channel.name,reactions.name`).
- Preserves top-level envelopes (`next_oldest`, `next_cursor`, `has_more`, `users`, counts, `account_status`, etc.) and requested key order.
- Missing keys are omitted without error; items matching zero fields remain `{}` so counts stay consistent.
- Fails locally with `invalid_input` before any Slack HTTP call if passed without `--json`/`--stream` or if malformed.

---

## MCP Server (`slack-blood mcp`)

Supports MCP `2025-06-18`, `2025-11-25`, and stateless `2026-07-28` (`server/discover`), with `serverInfo.title`, tool `title`s, `annotations`, `structuredContent` + `TextContent` fallback, and a 5-minute `CachePolicy` TTL. Server startup is 100% lazy (no config, Keychain, TLS root, or network I/O until the first Slack `tools/call`).

Add `slack-blood` to any MCP stdio host (Claude Desktop, Cursor, Pi, etc.):

```json
{
  "mcpServers": {
    "slack-blood": {
      "command": "slack-blood",
      "args": ["mcp", "--lazy"]
    }
  }
}
```

- **Lazy mode (`--lazy` or `SLACK_BLOOD_MCP_LAZY=1`):** `tools/list` exposes only 2 compact discovery tools (`slack_tool_schema` and `slack_guide`, ~1.5 KB instead of ~25 KB — ~94% less prompt overhead). All 29 Slack API tools stay `Unlisted` yet directly callable via `tools/call` after inspecting schemas on demand with `slack_tool_schema`.
- **Full catalog mode (`slack-blood mcp`):** lists all 31 tools in `tools/list` (recommended when your MCP host already lazily indexes `tools/list` client-side).
- Stdio stdout carries strictly JSON-RPC frames; all tool responses and errors are redacted before output.

**31 MCP tools:**
- **Auth & Discovery (3):** `slack_tool_schema`, `slack_guide`, `slack_auth_whoami`
- **Conversations (6):** `slack_conversations_list` (with `team_id` & `fields`), `slack_conversations_history`, `slack_conversations_thread`, `slack_conversations_unread`, `slack_conversations_watch` (bounded multi-poll), `slack_conversations_mark_read`
- **Messages & Drafts (11):** `slack_messages_get`, `slack_messages_send`, `slack_messages_reply`, `slack_messages_edit`, `slack_messages_delete`, `slack_messages_react`, `slack_messages_unreact`, `slack_messages_draft`, `slack_messages_list_drafts`, `slack_messages_send_draft`, `slack_messages_delete_draft`
- **Search (3):** `slack_search_messages`, `slack_search_channels`, `slack_search_people`
- **Users & Team (3):** `slack_users_list`, `slack_users_info`, `slack_team_info`
- **Files (5):** `slack_files_list`, `slack_files_info`, `slack_files_read`, `slack_files_download`, `slack_files_upload`

All 16 read/list/search/unread/watch tools accept the optional `fields` string parameter using the exact same dot-path syntax as CLI `--fields`.

---

## Environment Variables

| Variable | Purpose |
|---|---|
| `SLACK_BLOOD_WORKSPACE` | Workspace profile key, workspace ID, or workspace name override |
| `SLACK_BLOOD_TOKEN` | Ephemeral in-memory standard token (`xoxb-` / `xoxp-`); takes precedence over `SLACK_BOT_TOKEN` |
| `SLACK_BOT_TOKEN` | Fallback ephemeral in-memory standard token |
| `SLACK_BLOOD_CONFIG_DIR` | Override config directory (default: `~/.config/slack-blood`) |
| `SLACK_BLOOD_BROWSER` | Explicit Chromium/Chrome/Edge/Brave binary path (no fallback scan if set) |
| `SLACK_BLOOD_BROWSER_PROFILE` | Override owned Chromium profile directory |
| `SLACK_BLOOD_AUTO_REFRESH` | Set to `0`, `false`, `off`, or `no` to disable automatic headless token refresh |
| `SLACK_BLOOD_MCP_LAZY` | Set to `1`, `true`, `yes`, or `on` to enable `slack-blood mcp --lazy` unlisted discovery mode |
| `SSL_CERT_FILE` | Optional custom CA PEM bundle path for TLS verification (e.g., corporate proxy CAs) |
| `SLACK_BLOOD_TLS_ROOTS` | Set to `system` to force OS Keychain TLS root lookup instead of fast PEM bundle reads |

---

## Performance: `slack-blood` vs `slackcli`

Measured locally on **Apple M3 Max (`Darwin arm64`)** comparing release builds of `slack-blood` (`blood 0.0.29`, `blood build --release`) and upstream [`slackcli`](https://github.com/shaharia-lab/slackcli) `0.21.1` (`bun 1.5.0`, compiled standalone binary) using isolated empty temporary config directories (no network calls, no private workspace data). Full methodology and reproduction commands are in [docs/benchmarks.md](docs/benchmarks.md).

| Metric | `slack-blood` (Blood) | `slackcli` (Bun) | Difference |
|---|---:|---:|---:|
| Standalone binary size | **6.03 MiB** | 139.55 MiB | **23.2x smaller** |
| `--version` (median, 30 runs) | **6.45 ms** | 28.82 ms | **4.5x faster** |
| `--help` (median, 30 runs) | **5.60 ms** | 28.02 ms | **5.0x faster** |
| `auth list --json` (median, empty config) | **6.45 ms** | 28.86 ms | **4.5x faster** |
| Malformed `--fields` fail-fast (median) | **5.64 ms** | 31.15 ms | **5.5x faster** |
| Peak RSS memory (`auth list --json`) | **3.12 MiB** | 47.78 MiB | **15.3x lower** |
| `slack-blood guide overview` (median) | **5.91 ms** | — | built-in |
| `slack-blood mcp` init + `tools/list` (31 tools) | **5.28 ms** | — | built-in |
| Live HTTPS peak RSS (all read-only commands) | **14.0–15.6 MiB** | 53.5–56.3 MiB | **3.6–3.9x lower** |
| Live `auth whoami` / `users info` (median) | **201.2 / 200.2 ms** | 229.6 / 237.2 ms | **1.14–1.18x faster** |
| Live `users list --limit 25` (+ `--fields`) | **238.7 / 232.0 ms** | 360.0 / 374.6 ms | **1.51–1.61x faster** |
| Live `conversations history`/`read -l 20` | **222.9 ms** | 401.9 ms | **1.80x faster** |
| Live `search messages --fields` / `messages list-drafts` | **252.0 / 256.7 ms** | 292.5 / 297.0 ms | **1.16x faster** |
| Live `conversations unread --types dms --json` | **260.9 ms** | 13,675.1 ms | **52.4x faster** |
| Live `conversations unread --messages` (5 ch, cold / warm) | **4.23 s / 1.20 s** (69 KB) | 16.91 s (246 KB) | **4.0x / 14.0x faster** (**3.5x smaller**) |
| Live `conversations unread --messages --stream` (TTFE) | **351.2 ms** | 16,906.1 ms (batch) | **48.1x faster first channel** |
| Live 4-call agent sequence (`mcp` vs 4x CLI) | **782.0 ms** (15.6 MiB) | 14,415.9 ms | **18.4x faster** |

`slack-blood` uses fast OS PEM CA loading (`FastTlsRoots`), automatic HTTP response decompression (`http.Client.Decompress`), right-sized `users.list` pages, and non-blocking `cache.json` updates (`RenameOnly`, skipping fresh unchanged entries), beating `slackcli` on all 15 benchmarked live commands while using ~3.8x less RAM. See [docs/benchmarks.md](docs/benchmarks.md) for the full offline and live tables.

---

## Documentation

- [skills/slack-blood/SKILL.md](skills/slack-blood/SKILL.md) — Agent skill instructions for discovering and safely operating `slack-blood`
- [docs/architecture.md](docs/architecture.md) — Module layout, Blood service/layer architecture, transport, caching, streaming, and MCP design
- [docs/authentication.md](docs/authentication.md) — Credential types, CDP token capture, Keychain/file secret storage, `dbd_download_scope`, and headless auto-refresh
- [docs/benchmarks.md](docs/benchmarks.md) — Offline and live read-only benchmark methodology and results vs `slackcli`

---

## Development

```bash
make help                         # List all Makefile targets
make verify                       # check + offline tests (236) + lint (0 findings)
make test-network                 # Unauthenticated api.test network smoke test
make build                        # Build release binary to bin/slack-blood
```

---

## License

MIT License — see [LICENSE](LICENSE). Ported from [`shaharia-lab/slackcli`](https://github.com/shaharia-lab/slackcli) (Copyright (c) 2025 Shaharia Lab, MIT License).
