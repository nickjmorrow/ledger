# Ledger web view

Ledger in a browser, for a computer where the apps can't be installed: the current cycle and Today, issue lists by status, an issue's properties, description and sub-issues, creating and editing issues, and search, behind a passkey. It is built the same way as the Grimoire web view.

It is a second screen onto the hub's database, not another client: the server runs the `ledger` CLI for every read and write, with the hub's device name, so a new issue is numbered MOR-n at once and edits reach the apps by ordinary sync. The browser keeps nothing.

```
 browser (React) ──/api──▶ Node server (Hono) ──▶ ledger --db <hub database> --device hub
        ▲                        │
        └── passkey sign-in ─────┘   reads the Grimoire web view's enrolled passkeys (same host)
```

- **One passkey for both sites.** A passkey belongs to a host name, not a port. This site runs on the same host as the Grimoire web view and checks sign-ins against the passkeys enrolled there (`LEDGER_WEB_PASSKEYS`, read only). It never adds, changes or removes a passkey, so it has no enrollment page; passkeys are managed on Grimoire's private-network page. It keeps its own record of each passkey's signature counter.
- **Sessions** live in server memory: 8 hours at most, 30 minutes idle. A restart signs everyone out. The cookie is `ledger_session` (a browser shares cookies between ports of one host, so it can't be Grimoire's name).
- **Writes** need the site's own `Origin` and an `X-Ledger: 1` header. Every field is checked before it reaches the CLI, and request text only reaches the CLI as an option's value or after `--`.
- **Headers:** a self-only Content-Security-Policy, `no-store` on everything, `nosniff`, `no-referrer`, no framing.

## Running it

Requirements: Node 26+, pnpm, and a `ledger` built from this checkout.

```sh
swift build -c release --product ledger --package-path ../CLI
pnpm install
cp .env.example .env    # then fill it in
pnpm build && pnpm start
```

`scripts/check` runs format, lint, types, the server tests and the Playwright checks, all on a throwaway database with made-up issues. The browser checks sign in with Chromium's fake passkey device holding a test passkey made for the run. The repo's own `scripts/check` runs it too.

`ops/deploy.sh` checks, builds, copies the app to the server in `.env` and (re)starts the launchd service `com.nicholai.ledger-web`, listening on 127.0.0.1 only. `ops/deploy.sh --publish` also adds the Tailscale Funnel route that puts it on the public internet.

## Keys

`c` new issue, `/` search, Escape closes the issue panel.
