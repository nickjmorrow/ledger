import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { serverConfig } from './config.ts'

describe('serverConfig', () => {
  const dir = mkdtempSync(join(tmpdir(), 'ledger-web-config-'))
  afterAll(() => rmSync(dir, { recursive: true, force: true }))
  const db = join(dir, 'ledger.sqlite')
  writeFileSync(db, '')
  const env = { LEDGER_WEB_DB: db, LEDGER_WEB_RP_ID: 'tasks.test', LEDGER_WEB_ORIGIN: 'https://tasks.test:10000', LEDGER_WEB_PASSKEYS: join(dir, 'p.json') }

  it('reads the settings', () => {
    expect(serverConfig(env)).toMatchObject({ db, rpId: 'tasks.test', origin: 'https://tasks.test:10000', device: 'hub', port: 8798 })
  })

  it('refuses a database path with no file, an origin off the passkeys host, and a missing setting', () => {
    expect(() => serverConfig({ ...env, LEDGER_WEB_DB: join(dir, 'typo.sqlite') })).toThrow(/names no file/)
    expect(() => serverConfig({ ...env, LEDGER_WEB_ORIGIN: 'https://other.test:10000' })).toThrow(/LEDGER_WEB_RP_ID/)
    expect(() => serverConfig({ ...env, LEDGER_WEB_RP_ID: '' })).toThrow()
  })
})
