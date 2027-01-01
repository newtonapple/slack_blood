# AGENTS.md

This is a Blood (`0.0.29`) package (`package.blood` + `src/*.blood`, namespace `slack_blood`) that compiles to a native CLI and 31-tool MCP stdio server (`bin/slack-blood`).

## Blood Workflow

- Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
- Run `make verify` (or `blood check`, `blood test --skip-tag network`, `blood lint`) after edits; require `0` lint findings before committing.
- Build with `make build` (`blood build --release -o bin/slack-blood`; `bin/` is gitignored). `make ensure-blood` installs Blood automatically if absent.

## Where to Look

- `README.md` — project overview, quick start, CLI & MCP summary, env vars, and benchmark highlights.
- `skills/slack-blood/SKILL.md` — agent skill instructions for safely using `slack-blood` against Slack workspaces.
- `docs/architecture.md` — repository file/folder layout, module map, Blood service/layer architecture, rate limiting, caching, streaming, and MCP stdio design.
- `docs/authentication.md` — credential model (`WorkspaceCredentials` / `WorkspaceMetadata`), 4-tier workspace selection, `SecretStore` (`file` vs macOS `keychain`), CDP capture flow, `dbd_download_scope`, and `--headless=new` auto-refresh.
- `docs/benchmarks.md` — reproducible offline benchmark harness and `slack-blood` vs `slackcli` comparison.
- `src/` — all source and unit test files (`*_tests.blood` live alongside their module in `namespace slack_blood`):
  - Core & security: `types.blood`, `errors.blood`, `redaction.blood`, `multipart.blood`, `secrets.blood`, `workspaces.blood`, `tls_roots.blood`
  - Browser CDP auth & refresh: `cdp.blood`, `browser_launcher.blood`, `browser_auth.blood`, `session_refresh.blood`
  - Slack API & workflows: `slack_client.blood`, `targets.blood`, `mrkdwn.blood`, `workflows.blood`, `files.blood`, `json_fields.blood`, `guide.blood`
  - Entrypoints: `cli.blood`, `mcp_server.blood`, `main.blood`

## Git & Commit Conventions

- Follow [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):
  - Format: `<type>[optional scope]: <lowercase imperative description>` (no trailing period; optional blank line + body/footers).
  - Common types: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `chore`, `ci`.
  - Use `!` or a `BREAKING CHANGE:` footer for breaking CLI/MCP/config changes.
- Keep commits scoped, clean, and passing (`blood check`, `blood test --skip-tag network`, `blood lint`).

## Privacy & Security Rules

- Never commit or document real Slack tokens, cookies, workspace/team/channel/user IDs, workspace names, or message contents.
- Never inspect or print `~/.config/slack-blood/` secret files (`secrets.json`, `browser-profile/`).
- Keep automated tests 100% offline using Blood test layers (`http.Client.Stub`, `MemFs`, `Clock.Test`, `SecretStore.Memory`, `CdpSocket.Stub`, `Stdio.Capture`), except explicitly tagged `@tag("network")` unauthenticated smoke tests.
