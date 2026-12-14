// Starts the web view on 127.0.0.1; the host's proxy decides who can reach it.

import { join } from 'node:path'
import { serve } from '@hono/node-server'
import { createApp } from './app.ts'
import { Passkeys, Sessions } from './auth.ts'
import { type Config, serverConfig } from './config.ts'
import { makeLedger } from './ledger.ts'
import { Tracker } from './tracker.ts'

function config(): Config {
  try {
    return serverConfig(process.env)
  } catch (err) {
    console.error(`ledger-web: ${(err as Error).message}`)
    process.exit(1)
  }
}

const cfg = config()
const passkeys = new Passkeys({ rpId: cfg.rpId, origin: cfg.origin, enrolled: cfg.passkeys, counters: join(cfg.dataDir, 'counters.json') })
const app = createApp({
  tracker: new Tracker(makeLedger(cfg.ledgerBin, cfg.db, cfg.device)),
  passkeys,
  sessions: new Sessions(Date.now, passkeys.isEnrolled),
  origin: cfg.origin,
  clientDir: join(import.meta.dirname, '../../dist/client'),
})

serve({ fetch: app.fetch, hostname: '127.0.0.1', port: cfg.port }, (info) => console.log(`ledger-web listening on http://127.0.0.1:${info.port}`))
