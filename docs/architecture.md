# Architecture

`slack-blood` is a single-package Blood (`0.0.29`) application (`namespace slack_blood`) that compiles into one native executable serving both a CLI (`slack-blood <command>`) and an MCP stdio server (`slack-blood mcp`).

It is ported from [`shaharia-lab/slackcli`](https://github.com/shaharia-lab/slackcli) and structured around Blood's **effect-typed services and layers** so every OS boundary (filesystem, clock, environment, HTTP, subprocesses, Keychain, Chrome DevTools WebSockets, lockfiles) is swappable for deterministic offline testing.

---

## File & Folder Structure

### Repository Layout

```text
.
├── AGENTS.md                   # Coding-agent instructions, Blood workflow, and commit conventions
├── LICENSE                     # MIT License (upstream slackcli + slack-blood)
├── Makefile                    # Blood bootstrap, build, install, check, test, and lint targets
├── README.md                   # Project overview, auth guide, CLI/MCP reference, and benchmarks
├── skills/
│   └── slack-blood/
│       └── SKILL.md            # Agent skill doc (compatible with `npx skills add`)
├── package.blood               # Blood package manifest, dependencies, and capabilities
├── package.lock                # Locked Blood package graph
├── bin/                        # Compiled native binary output (gitignored; bin/slack-blood)
├── docs/
│   ├── architecture.md         # System architecture, module map, and data flows (this file)
│   ├── authentication.md       # Auth types, CDP capture, Keychain/file store, headless refresh
│   └── benchmarks.md           # Offline benchmark methodology and slack-blood vs slackcli results
└── src/
    ├── main.blood              # Entrypoint providing live OS, FastTlsRoots, HTTP Decompress, MCP, refresh
    ├── tls_roots.blood         # Fast PEM TLS root loader (/etc/ssl/cert.pem, SSL_CERT_FILE, fallback)
    ├── cli.blood               # CLI subcommands, flag parsing, NDJSON --stream, watch, SecretStoreRouter
    ├── mcp_server.blood        # 31-tool MCP stdio JSON-RPC server (eager & --lazy unlisted modes)
    ├── guide.blood             # Built-in 12-topic `slack-blood guide` engine
    ├── json_fields.blood       # `--fields` dot-path parser and envelope-preserving JSON projector
    ├── slack_client.blood      # Dual-auth Slack HTTP transport, rate limiter, retry split
    ├── workflows.blood         # Drafts, unread catch-up/streaming, watch polling, search, users, team
    ├── files.blood             # Secure file downloads, inline text read, 3-step external uploads
    ├── targets.blood           # Slack URL/ID/#channel/@user resolution and bounded 900s cache.json
    ├── mrkdwn.blood            # Mention resolution and Slack mrkdwn <-> Block Kit rich_text
    ├── session_refresh.blood   # SingleFlight + 0600 OS flock automatic headless session renewal
    ├── browser_auth.blood      # 7-call CDP token capture and interactive stale-session retry
    ├── browser_launcher.blood  # Chromium discovery, .slack-blood-owned sentinel, isolated spawn
    ├── cdp.blood               # Minimal Chrome DevTools Protocol multiplexer over http.WsConn
    ├── workspaces.blood        # workspaces.json CRUD, key derivation, 4-tier workspace selection
    ├── secrets.blood           # PrivateFileIo (0700/0600) and SecretStore (File, Keychain, Memory)
    ├── multipart.blood         # Collision-free multipart form-data encoder
    ├── redaction.blood         # Secret scrubbing and strict Slack origin/cookie validators
    ├── errors.blood            # SlackError, 9 ErrorCodes, retryability, JSON stderr serialization
    ├── types.blood             # Shared auth, workspace metadata, and Redacted credential types
    └── *_tests.blood           # Colocated offline unit/integration tests (+ 1 network api.test smoke)
```

### Runtime Config Layout (`~/.config/slack-blood/`, override via `SLACK_BLOOD_CONFIG_DIR`)

```text
~/.config/slack-blood/                  # 0700 directory
├── workspaces.json                     # 0600 non-secret profile metadata & default_workspace
├── secrets.json                        # 0600 file-backend secrets (empty `{}` when using Keychain)
├── cache.json                          # 0600 bounded 900s TTL channel/user lookup cache
├── browser-profile.refresh.lock        # 0600 OS flock lockfile for cross-process refresh serialization
└── browser-profile/                    # 0700 dedicated Chromium profile (isolated from personal Chrome)
    └── .slack-blood-owned              # Ownership sentinel required before launch or cleanup
```

---

## Module Map (`src/`)

| Module | Responsibility | Tests |
|---|---|---|
| `main.blood` | Entrypoint providing live OS/network/`FastTlsRoots`/`http.Client.Decompress`/MCP/refresh layers | — |
| `tls_roots.blood` | `FastTlsRoots` layer reading `SSL_CERT_FILE` or standard OS CA PEM bundle (`/etc/ssl/cert.pem`) in `< 1 ms`, with `SLACK_BLOOD_TLS_ROOTS=system` & `TlsRoots.Live` fallback | `tls_roots_tests.blood` |
| `types.blood` | Core data types: `AuthType`, `TokenType`, `SecretBackend`, `DbdDownloadScope`, `WorkspaceMetadata`, `WorkspaceCredentials` (`std.Redacted<str>`) | — |
| `errors.blood` | Unified `SlackError`, 9 `ErrorCode` variants, retryability, Slack error mapping, structured JSON stderr encoding | `errors_tests.blood` |
| `redaction.blood` | Token/cookie redaction (`xox[a-z]-...`, `d=...`, `dbd=...`), canonical `slack_workspace_origin` validator, cookie domain checks | `redaction_tests.blood` |
| `multipart.blood` | Multipart form-data encoding with dynamic boundary collision avoidance and CRLF header sanitization | `multipart_tests.blood` |
| `secrets.blood` | `PrivateFileIo` (`0700` dir + `0600` atomic write), `SecretStore` (`File`, macOS `Keychain` via `security -i` stdin, `Memory`), credential pack/unpack/rollback | `secrets_tests.blood` |
| `workspaces.blood` | `workspaces.json` CRUD, corrupt-file recovery, storage key derivation, selector resolution, 4-tier `effective_selection` | `workspaces_tests.blood` |
| `cdp.blood` | Minimal Chrome DevTools Protocol multiplexer over `http.WsConn` (`CdpSocket` service, request/event routing, linear listener cleanup) | `cdp_tests.blood` |
| `browser_launcher.blood` | Chromium/Chrome/Edge/Brave binary discovery, `.slack-blood-owned` profile sentinel, spawn with isolated stdio & loopback `/json/list` discovery | `browser_tests.blood` |
| `browser_auth.blood` | 7-call CDP token capture (`localConfig_v2`, `Storage.getCookies`, `d`/`dbd` scoping, settle polling, interactive stale-session retry) | `browser_tests.blood` |
| `slack_client.blood` | Unified dual-auth HTTP transport (`SlackClient`), `SlackRateLimiter` (2 concurrent, 200ms start-to-start pacing), retry policy split, `file_auth_headers` | `slack_client_tests.blood` |
| `session_refresh.blood` | Automatic headless token renewal (`SingleFlight` coalescing, `RefreshLockIo` `0600` OS `flock` / identity-checked `Mem`, `SessionRefreshHooks`, `request_with_auto_refresh`) | `session_refresh_tests.blood` |
| `targets.blood` | Slack URL/permalink/ID/`#channel`/`@user`/email parsing (`TargetExpect`), bounded 900s TTL `cache.json` (`LookupCache`), cached/live resolution | `targets_tests.blood` |
| `mrkdwn.blood` | `<@U...>` / `<#C...>` / link mention resolution, Slack `mrkdwn` <-> Block Kit `rich_text` conversion, overflow-safe ordered list rendering | `mrkdwn_tests.blood` |
| `workflows.blood` | Native drafts, unread catch-up (summary + `stream_unread_detailed` + `fetch_unread_detailed`), `watch_conversation` polling, `mark_conversation_read`, `search_channels`/`search_people`, `list_users`, `open_conversation`, `fetch_team_info` | `workflows_tests.blood` |
| `files.blood` | Strict `https://*.slack.com` file download (manual redirect stripping, HTML sign-in sniffing, `0600` output pre-validation), `read_slack_file_text` (10 MiB cap), 3-step `upload_files_external` (with per-step auto-refresh) | `files_tests.blood` |
| `json_fields.blood` | `slackcli`-compatible `--fields` dot-path parser, field-tree builder, envelope-preserving JSON projection, pretty/NDJSON encoding | `json_fields_tests.blood` |
| `guide.blood` | Built-in 12-topic `slack-blood guide` engine (`GuideTopic`, `find_guide_topic`, `format_guide_list`) | `guide_tests.blood` |
| `cli.blood` | `@derive(cli.Command)` CLI tree, `SecretStoreRouter`, `AutoLoginRunner`, `SessionRefreshHooks.Live`, all command handlers, NDJSON `--stream` & `watch`, structured stderr errors | `cli_tests.blood` |
| `mcp_server.blood` | 31-tool MCP stdio JSON-RPC server (`2025-06-18`/`2025-11-25`/`2026-07-28`), `title`s, `CachePolicy`, `structuredContent`, `--lazy` unlisted progressive discovery (`slack_tool_schema`), `fields` projection, bounded `slack_conversations_watch`, `slack_guide`, output redaction | `mcp_server_tests.blood` |

---

## High-Level Data Flow

```mermaid
flowchart TD
    User["User / Coding Agent"] --> CLI["cli.blood (CLI subcommands)"]
    User --> MCP["mcp_server.blood (31 MCP stdio tools; --lazy mode)"]

    CLI --> Guide["guide.blood (12 offline topics)"]
    MCP --> Guide

    CLI --> Router["SecretStoreRouter + workspaces.blood"]
    MCP --> Router
    Router --> FileStore["SecretStore.File (0600 secrets.json)"]
    Router --> Keychain["SecretStore.Keychain (macOS security -i)"]

    CLI --> Targets["targets.blood + cache.json (900s TTL)"]
    MCP --> Targets

    CLI --> Workflows["workflows.blood / files.blood / mrkdwn.blood"]
    MCP --> Workflows
    Targets --> Client

    Workflows --> Client["SlackClient + SlackRateLimiter"]
    Client --> HTTP["http.Client.Live (HTTPS only, public IPs, no redirects)"]

    CLI --> Refresh["SessionRefresher (SingleFlight + 0600 OS flock)"]
    MCP --> Refresh
    Refresh --> Subproc["Isolated headless subprocess (--headless=new)"]
    Subproc --> Browser["browser_launcher + cdp + browser_auth"]
    Browser --> Chrome["Owned Chromium profile (.slack-blood-owned)"]

    CLI --> Fields["json_fields.blood (--fields / NDJSON)"]
    MCP --> Fields
```

---

## Key Architectural Decisions

### 1. Effect-Typed Services & Offline Testability

Every external side effect is declared via Blood `service` / `layer` pairs rather than global singletons:

- `http.Client`: `http.Client.Live` in production vs `http.Client.Stub` in tests.
- `PrivateFileIo`: `Live` (`0700` dir + `0600` atomic `replace_file_bytes_with_mode`) vs `Mem` (`std.sys.MemFs`).
- `SecretStore`: `File`, `Keychain`, and `Memory`.
- `RefreshLockIo`: `Live` (open `0600` fd + OS `flock`) vs `Mem` (exclusive `CreateNew` + `(FileId, mtime_ns)` identity verification).
- `SessionRefreshHooks`: `shareable service` so `SingleFlight` can fan across `std.tasks.PoolTasks`; `Live` depends solely on shareable host services (`Fs`, `Clock`, `Process`, `PrivateFileIo`) and self-execs `Process.self_path()` for headless refresh.
- `CdpSocket`: `Live` (`http.WsConn`) vs `Stub` (deterministic in-memory frame channels).

This allows **236 offline tests** to run in seconds without network access, real Chrome processes, or touching `~/.config/slack-blood`.

### 2. Fail-Closed HTTP Security Boundaries

- **`http.Client.Live`** is fail-closed by default: HTTPS only, public IP addresses only, and automatic redirects disabled so Slack credentials can never be forwarded to arbitrary hosts or downgraded to HTTP.
- **Loopback exception is tightly scoped:** Only Chrome's local DevTools HTTP endpoint (`http://127.0.0.1:<port>/json/list`) inside `browser_launcher.blood` provides a scoped `http.ClientFetch(allow_http: true, allow_private_ips: true)` layer, and verifies the returned WebSocket URL is strictly loopback before connecting.
- **File downloads (`files.blood`):** Validate `https://*.slack.com` with zero userinfo, zero explicit port (including `:443`), and zero control bytes. Redirects are handled manually up to 5 hops: once any redirect leaves `*.slack.com`, `left_slack` latches to `true` so credentials are stripped and never re-attached even if a later hop redirects back to Slack.

### 3. Rate Limiting & Idempotent Retry Split

`SlackRateLimiter` combines a shared `std.sync.Semaphore` (max `2` in-flight requests) with a `std.sync.Mutex<ratelimit.Limiter>` enforcing a `200 ms` minimum start-to-start interval driven by `std.sys.Clock`.

Retry policy (`slack_client.blood`):
- **HTTP `429` (`Retry-After`)**: retried for **all** methods (reads and writes), sleeping outside the semaphore permit so other requests are not blocked behind a single `Retry-After` wait.
- **HTTP `5xx` and transient network/transport errors**: retried **only** for the explicit allowlist of read-only Slack API methods (`is_read_method`). Writes are never blindly retried on uncertain network failures.
- **HTTP `3xx` redirects on API calls**: immediately refused (never followed with auth headers).
- **HTTP `401`/`403` on stored browser profiles**: classified as `session_rejected = true`, triggering at most one automatic headless session renewal.

### 4. Bounded Lookup Cache (`cache.json`)

`targets.blood` maintains `~/.config/slack-blood/cache.json` (`0600` via `PrivateFileIo`):
- **TTL:** 900 seconds (15 minutes), checked with saturating subtraction to handle clock skew safely.
- **Size caps:** At most 2,000 channels and 2,000 users per profile, retaining newest entries.
- **Corrupt-file recovery:** Invalid JSON or unreadable cache files degrade cleanly to an empty cache instead of failing commands.
- **Unread acceleration:** `conversations unread` and `conversations unread --messages` pre-filter `client.counts` buckets by `--types`, rank and cap to `max_conversations` before calling `conversations.info`, reuse cached channel/user records and embedded `msg.user_profile` blocks, and persist newly resolved records back to `cache.json`.

### 5. Streaming & Watch Engine

- **Streaming #1 (`--stream` NDJSON):** `stream_unread_detailed` invokes an `on_channel` callback immediately after each unread channel's `conversations.history` finishes, flushing one single-line NDJSON object via `Stdio.write_out_or_broken_pipe` (stopping cleanly with zero wasted calls on `BrokenPipe`). `conversations history --stream` similarly flushes each message line followed by a `done` envelope.
- **Streaming #2 (`watch_conversation`):** Polls `conversations.history` or `conversations.replies` using an exclusive `next_oldest` cursor computed across all raw returned messages **before** `--exclude-self` / `--exclude-replies` filtering (so filtered messages never loop). When `--oldest` is omitted, it performs one `limit=1` seed fetch so watching starts cleanly at the current tip.
- **MCP Watch (`slack_conversations_watch`):** Wraps `watch_conversation` with strict bounds (`interval_secs` 1..30, `max_polls` 1..30, `max_events` 1..200) so tool calls remain bounded and never stall an MCP host.

### 6. MCP Stdio Isolation

`mcp_server.blood` runs over Blood's `mcp` + `mcp.stdio` packages:
- Stdout is reserved strictly for newline-delimited MCP JSON-RPC frames.
- Chromium spawns with null stdin/stdout/stderr, and headless session refresh executes via `Process.run_status` (capturing child stdout/stderr) so background refreshes can never corrupt the JSON-RPC stream.
- All tool results and error messages pass through `redact_text` before serialization.
- Unadvertised MCP client capabilities/requests use `UnhandledRequestPolicy.Reject`.

### 7. Linear Resource Safety

Blood's linear type checking enforces cleanup of OS handles on every normal and error exit path:
- `IoChild` (Chromium subprocess), `LaunchedBrowser`, `RefreshLockGuard` (holding `std.os.Fd` under `flock`), `std.tasks.Task`, and `CdpListener` vectors are always consumed via `defer` or `drain_with`.
- No cloning `.get()`/`.at()` calls on JSON/Vec/Map hot paths (`get_view`/`at_view` everywhere), and checked integer arithmetic uses saturating helpers on untrusted Slack JSON inputs (such as ordered `rich_text_list` offsets).
