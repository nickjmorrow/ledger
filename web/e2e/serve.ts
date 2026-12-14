// Starts the web view against a throwaway database for the Playwright checks. Never touches a real database.
// The database, the passkey files and the counter record are deleted when the process exits.
import { rmSync } from 'node:fs'
import { join } from 'node:path'
import { LEDGER_BIN, makeTestLedger } from '../src/server/testLedger.ts'
import { KEY_FILE, makeTestPasskey, ORIGIN, PORT } from './passkey.ts'

const { dir, db } = await makeTestLedger()
makeTestPasskey(join(dir, 'passkeys.json'))
Object.assign(process.env, {
  LEDGER_WEB_DB: db,
  LEDGER_BIN,
  LEDGER_WEB_DATA: join(dir, 'web-data'),
  LEDGER_WEB_PASSKEYS: join(dir, 'passkeys.json'),
  PORT: String(PORT),
  LEDGER_WEB_RP_ID: 'localhost',
  LEDGER_WEB_ORIGIN: ORIGIN,
})
for (const sig of ['exit', 'SIGINT', 'SIGTERM'] as const)
  process.on(sig, () => {
    rmSync(dir, { recursive: true, force: true })
    rmSync(KEY_FILE, { force: true })
    if (sig !== 'exit') process.exit(0)
  })

await import('../src/server/main.ts')
