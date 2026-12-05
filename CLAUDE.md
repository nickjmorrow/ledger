# Ledger

A personal Linear-style task tracker; see `docs/design.md` (design) and `docs/hub.md` (running the sync hub). Swift packages `Core`, `CLI`, `UI`, an XcodeGen project in `App/`, and an MCP server in `mcp/`.

- Test: `swift test --package-path Core`, `swift test --package-path CLI`, `swift test --package-path UI`; MCP: `python3 -m unittest discover -s mcp` (needs the release CLI built).
- Before calling a change done, run `scripts/check` (format, lint, every test suite; CI runs the same script, plus the app builds). `scripts/check --fast` is format and lint only; `swiftformat .` fixes formatting. Rules: `.swiftformat`, `.swiftlint.yml` (tests may force-cast: `*/Tests/.swiftlint.yml`).
- UI: before writing or changing SwiftUI, read SharedUI's rules (`AGENTS.md` in github.com/nickjmorrow/shared-ui; a local checkout is usually at `../shared-ui`). Colors are `ThemeColor` roles, type is `.textRole`, spacing and radii are `Space` and `Radius`, and shared components (`Chip`, `SectionLabel`, `EmptyState`, the button styles, `DisplayFormat`) come before app-made ones. `scripts/check` runs SharedUI's lint over `UI/Sources` and `App` from the vendored `lint/shared-ui` (never edit it; refresh it with shared-ui's `lint/sync` after moving to a newer version). A lint or format disable must be listed with a reason in `lint/suppressions.allow`.
- Machine-specific values (team id, hub URL and token) come from the gitignored `.env` via `scripts/generate-project.sh`; device ids and hosts live in the gitignored `CLAUDE.local.md`.
- This repo is public: tests, fixtures, sample data, docs and comments must be generic, with no personal data (real names, personal media or reading lists, calendars, health, money, machine names).
