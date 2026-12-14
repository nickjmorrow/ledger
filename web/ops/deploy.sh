#!/bin/zsh
# Run on your Mac: check, build, copy the app to the server, (re)start its launchd service there. The server is the
# ssh host in LEDGER_WEB_DEPLOY_HOST (.env); the app lands in ~/Projects/ledger-web there and uses the server's own
# `ledger` CLI on the hub's database.
#
# It is not reachable from outside the server until you pass --publish, which adds the Tailscale Funnel route
# (public internet) for LEDGER_WEB_FUNNEL_PORT. Without it the service listens on 127.0.0.1 only.
set -euo pipefail
cd "${0:A:h}/.."
set -a; source ./.env; set +a
host=${LEDGER_WEB_DEPLOY_HOST:?set LEDGER_WEB_DEPLOY_HOST in .env}
port=${PORT:-8798}
publish=0; [[ "${1:-}" == "--publish" ]] && publish=1

swift build -c release --product ledger --package-path ../CLI
scripts/check
pnpm exec vite build --logLevel warn
# The server runs its own ledger (the hub's, built from its own copy of this repo), which can be older than this
# checkout. Make sure it already refuses the way the web view expects, on a throwaway database.
probe() {
  zsh -l <<'PROBE'
bin=$HOME/.local/bin/ledger; scratch=$(mktemp -d)
$bin issue create --json='{"title":"x","due":"2026-02-30"}' --db=$scratch/probe.sqlite --device=hub 2>&1 | grep -q '"refused"'
ok=$?; rm -rf $scratch; exit $ok
PROBE
}
ssh "$host" "$(typeset -f probe); probe" || { echo "The server's ledger CLI is older than this web view: update the hub's CLI first (docs/hub.md)."; exit 1; }
rsync -az --delete --exclude node_modules --exclude .git --exclude test-results ./ "${host}:Projects/ledger-web/"
ssh "$host" 'zsh -lc "
  set -e
  export PATH=/opt/homebrew/bin:\$PATH
  cd ~/Projects/ledger-web && chmod 600 .env && pnpm install --prod --frozen-lockfile >/dev/null
  plist=~/Library/LaunchAgents/com.nicholai.ledger-web.plist
  rendered=\$(mktemp)
  sed \"s|__HOME__|\$HOME|g\" ops/com.nicholai.ledger-web.plist > \$rendered
  if ! cmp -s \$rendered \$plist; then
    launchctl bootout gui/\$(id -u)/com.nicholai.ledger-web 2>/dev/null || true
    cp \$rendered \$plist
    launchctl bootstrap gui/\$(id -u) \$plist
  else
    launchctl kickstart -k gui/\$(id -u)/com.nicholai.ledger-web
  fi
  rm -f \$rendered
"'
sleep 3
ssh "$host" "curl -sf http://127.0.0.1:${port}/api/auth/session >/dev/null && echo 'ledger-web is up on the server (127.0.0.1:${port})' || (tail -20 ~/Library/Logs/ledger-web.log; exit 1)"
if (( publish )); then
  ssh "$host" "zsh -lc '
    ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale
    \$ts funnel status | grep -q \":${LEDGER_WEB_FUNNEL_PORT} (Funnel on)\" || \$ts funnel --bg --https=${LEDGER_WEB_FUNNEL_PORT} http://127.0.0.1:${port} >/dev/null
  '"
  echo "published: ${LEDGER_WEB_ORIGIN} (public internet)"
fi
