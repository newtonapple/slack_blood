# Authentication & Security Design

This document describes how `slack-blood` models, captures, stores, scopes, and automatically renews Slack credentials.

---

## 1. Credential Model (`src/types.blood`)

All secret material is wrapped in `std.Redacted<str>`, which suppresses raw values in formatting/debug output and pairs with `redaction.blood` to scrub any leaked `xox[a-z]-...`, `d=...`, or `dbd=...` substrings from error messages and diagnostics.

```blood
pub enum AuthType {
    Standard,   // xoxb- (bot) or xoxp- (user) OAuth token
    Browser,    // xoxc- workspace token + xoxd- `d` cookie (+ optional `dbd` cookie)
}

pub enum SecretBackend {
    File,       // ~/.config/slack-blood/secrets.json (0600 atomic replace)
    Keychain,   // macOS Keychain generic passwords (service: "slack-blood")
}

pub enum DbdDownloadScope {
    Api,        // Never send `dbd` cookie on file downloads
    Workspace,  // Send `dbd` only to the workspace's exact canonical origin
    Files,      // Default: send `dbd` to workspace origin OR https://files.slack.com
}
```

Non-secret profile metadata (`WorkspaceMetadata`) is stored in `~/.config/slack-blood/workspaces.json`:
- `workspace_id`, `workspace_name`, `profile`, `user_id`
- `auth_type` (`"standard"` or `"browser"`), `token_type` (`"bot"` or `"user"` for standard auth)
- `workspace_url` (validated canonical `https://<host>` origin, no path/query/userinfo/port)
- `user_agent` (captured browser User-Agent)
- `secret_backend` (`"file"` or `"keychain"`)

No token, cookie, or secret is ever written to `workspaces.json`.

---

## 2. Workspace Selection Precedence (`src/workspaces.blood`)

`effective_selection` resolves the active workspace using 4 strict tiers:

1. **CLI `--workspace <selector>`** — resolves by exact map key -> unique `profile` -> unique `workspace_id` -> unique `workspace_name`. Fails `InvalidInput` on unknown or ambiguous selectors (never silently falls back to default).
2. **`SLACK_BLOOD_WORKSPACE` env var** — same strict resolution rules; hard error if unknown or ambiguous.
3. **Ephemeral env token** — `SLACK_BLOOD_TOKEN`, then `SLACK_BOT_TOKEN`. Used in-memory only (`source: "env_token"`), never persisted to disk.
4. **Stored default** — `default_workspace` from `workspaces.json` (or the sole profile if unset).

---

## 3. Secret Storage Backends (`src/secrets.blood`, `src/cli.blood`)

### Key Namespace

Every secret is keyed by `<profile>:<kind>` (parsed on the **last** `:` so profile names containing colons remain unambiguous):

- Standard auth: `<profile>:token`
- Browser auth: `<profile>:xoxc`, `<profile>:xoxd`, and optionally `<profile>:dbd` (JSON object packing `{ "value": "...", "scope": "files"|"workspace"|"api" }`)

### `SecretStore.File`

- Directory `~/.config/slack-blood` created with mode `0700`.
- `secrets.json` written atomically via `std.os.replace_file_bytes_with_mode(..., Durability.Synced, 0o600u32)` so partial writes or loose permissions never occur.
- `put_workspace` writes secrets **before** updating `workspaces.json` so metadata never points at missing secrets.

### `SecretStore.Keychain` (macOS)

- Uses `/usr/bin/security` with generic password service name `slack-blood`.
- **Writes use `/usr/bin/security -i` via stdin**, passing a quoted `add-generic-password -U -s "slack-blood" -a "<key>" -w "<value>"` command so secrets never appear in process `argv` / `ps`.
- Enforces printable ASCII (`0x20..=0x7E`), rejects NUL/CR/LF bytes, and enforces the strict `< 4095`-byte `security -i` line limit before invoking `security`.
- Reads use `security find-generic-password -s slack-blood -a <key> -w`.

### Rollback & Backend Migration Hygiene

- Storing browser credentials rolls back already-written `xoxc`/`xoxd` keys if a subsequent key write fails, and deletes any stale `dbd` key when a refreshed session has no `dbd` cookie.
- Switching a profile's `auth_type` (standard <-> browser) deletes stale credential kinds from the old auth type.
- Switching a profile's `secret_backend` (`file` <-> `keychain`) deletes the profile's keys from the previous backend (`SecretStoreRouter.Live.store_workspace`), so migrating all profiles to Keychain empties `secrets.json`.
- `auth remove <selector> --yes` deletes both metadata and secrets from that profile's backend and promotes a new default workspace if needed. `auth logout` clears all profiles across both backends and removes the owned Chromium profile unless `--keep-browser-session` is passed.

---

## 4. Browser Token Capture via CDP (`src/browser_launcher.blood`, `src/cdp.blood`, `src/browser_auth.blood`)

```mermaid
sequenceDiagram
    participant CLI as slack-blood
    participant Chrome as Owned Chromium (CDP)
    participant Slack as Slack API

    CLI->>CLI: Verify/create ~/.config/slack-blood/browser-profile (0700 + .slack-blood-owned)
    CLI->>Chrome: Spawn Chromium (--remote-debugging-port=0, --user-data-dir=..., [--headless=new])
    CLI->>Chrome: GET http://127.0.0.1:<port>/json/list (scoped loopback fetch)
    CLI->>Chrome: Connect WebSocket (verify loopback WS URL)
    CLI->>Chrome: Page.enable, Page.navigate(start_url)
    loop Poll until ready / timeout
        CLI->>Chrome: Runtime.evaluate (read localConfig_v2 teams + xoxc tokens)
        CLI->>Chrome: Storage.getCookies (read xoxd `d` and optional `dbd` on *.slack.com)
    end
    CLI->>Chrome: Runtime.evaluate (navigator.userAgent)
    CLI->>Slack: POST <origin>/api/auth.test (verify each captured workspace)
    CLI->>CLI: Persist secrets to SecretStore, then workspaces.json
    CLI->>Chrome: Browser.close + wait/reap process
```

Security invariants of browser capture:
- **Owned-profile sentinel (`.slack-blood-owned`):** `slack-blood` refuses to launch against or delete any non-empty profile directory that does not contain `.slack-blood-owned`. It never reads or touches a user's personal Chrome profile.
- **No silent browser fallback:** If `SLACK_BLOOD_BROWSER` is set, only that exact path is used.
- **Origin validation:** `slack_workspace_origin` enforces `https://<host>` with `*.slack.com`, rejecting `app.slack.com`, `http://`, userinfo, explicit ports (including `:443`), query/fragment, and control/whitespace characters.
- **Interactive stale-session retry:** In interactive mode (not `--headless`), if the captured `xoxc` fails `auth.test`, `slack-blood` keeps the same open CDP session (without re-navigating) and waits for the user to finish signing in to expose a distinct fresh `xoxc`.

---

## 5. Automatic Headless Token Refresh (`src/session_refresh.blood`, `src/cli.blood`)

When a stored browser profile fails a Slack request with HTTP `401` or `403` (`session_rejected: true`):

1. **Preconditions:** Must be a stored `.Browser` profile, `SLACK_BLOOD_AUTO_REFRESH` must not be `0`/`false`/`off`/`no`, `browser-profile/` must pass `is_owned_profile_dir`, and `workspace_url` must pass `slack_workspace_origin`. Standard tokens and HTTP `200` `invalid_auth` responses never trigger auto-refresh.
2. **In-process coalescing:** `SessionRefresher` uses `std.sync.SingleFlight` keyed by `profile` so concurrent tool calls share one refresh.
3. **Cross-process locking:** `RefreshLockIo.Live` acquires a non-blocking exclusive OS `flock` (`std.os.lock_file` + `0600` mode, refusing symlinks/dirs) on `~/.config/slack-blood/browser-profile.refresh.lock`. Holding an open fd inside linear `RefreshLockGuard` guarantees kernel-enforced release on exit or crash with zero stale-lock TOCTOU races.
4. **Post-lock reuse:** Once the lock is acquired, `SessionRefreshHooks.lookup_credentials(profile)` compares stored credentials against the client's actual stale credentials (`client.credentials()`). If a peer process already renewed them, the fresh credentials are returned immediately with zero Chrome launches.
5. **Isolated headless capture:** `SessionRefreshHooks.Live` resolves the profile's exact `secret_backend` from `workspaces.json` and spawns `std.sys.Process.self_path()` with:
   ```
   auth login-auto --headless --workspace-url <origin> --timeout <secs> --secret-backend <backend> --json
   ```
   - Chromium runs with `--headless=new` and null stdio (no visible browser window pops up; MCP stdio stdout stays uncontaminated).
   - In headless single-origin mode, `login_auto_on_session` skips unrelated origins from the shared Chrome profile and always preserves each existing profile's `secret_backend` (preventing any silent Keychain -> `secrets.json` downgrade).
6. **Single retry:** Retries the failed Slack operation at most once (and `upload_files_external` retries per API step so already-uploaded files in a multi-file batch are never re-uploaded).

---

## 6. File Download Auth Scoping (`src/slack_client.blood`, `src/files.blood`)

- Initial download URLs must pass `assert_slack_file_url` (`https://*.slack.com`, no userinfo, no explicit port, no control/whitespace bytes).
- On `*.slack.com` hops before leaving Slack:
  - Standard auth sends `Authorization: Bearer <token>`.
  - Browser auth sends `Cookie: d=<xoxd>[; dbd=<dbd>]`, `Origin: https://app.slack.com`, and captured `User-Agent`, governed by `dbd_download_scope`:
    - `Api`: never sends `dbd`.
    - `Workspace`: sends `dbd` only to the workspace's exact canonical origin.
    - `Files` (default): sends `dbd` to the workspace origin or `https://files.slack.com`.
- Redirects (up to 5 hops) require HTTPS, non-empty host, zero userinfo, and zero control bytes. Once any hop goes off `*.slack.com` (for example to a presigned S3/CDN URL), all Slack auth headers are stripped and `left_slack` prevents re-attaching credentials on any later hop.
- 2xx responses from sign-in paths or containing Slack sign-in HTML markers in the first 8 KiB are rejected as `auth_failed` rather than saved to disk.
