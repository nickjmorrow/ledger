// Settings from the environment. Machine values (database, host name, file paths) are never in the repo.

import { existsSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'

export type Config = {
  port: number
  /** The hub's database, which every read and write goes to. Required: the CLI's own default is a Mac app's database. */
  db: string
  ledgerBin: string
  /** The device name the hub's own writes carry (`hub`, so they are numbered MOR-n at once). */
  device: string
  dataDir: string
  rpId: string
  origin: string
  /** The enrolled-passkey file Grimoire's web view keeps, read only. */
  passkeys: string
}

function port(value: string | undefined, fallback: number, name: string): number {
  const n = value === undefined || value === '' ? fallback : Number(value)
  if (!Number.isInteger(n) || n < 1 || n > 65535) throw new Error(`${name} must be a port number, got "${value}"`)
  return n
}

function required(env: NodeJS.ProcessEnv, name: string): string {
  const v = env[name]
  if (!v) throw new Error(`${name} is not set (see .env.example)`)
  return v
}

function origin(env: NodeJS.ProcessEnv, name: string): string {
  const v = required(env, name)
  if (new URL(v).origin !== v) throw new Error(`${name} must be an origin like https://tasks.example.com:10000, got "${v}"`)
  return v
}

export function serverConfig(env: NodeJS.ProcessEnv): Config {
  const cfg = {
    port: port(env.PORT, 8798, 'PORT'),
    db: required(env, 'LEDGER_WEB_DB'),
    ledgerBin: env.LEDGER_BIN || join(homedir(), '.local/bin/ledger'),
    device: env.LEDGER_WEB_DEVICE || 'hub',
    dataDir: env.LEDGER_WEB_DATA || join(homedir(), 'Library/Application Support/LedgerWeb'),
    rpId: required(env, 'LEDGER_WEB_RP_ID'),
    origin: origin(env, 'LEDGER_WEB_ORIGIN'),
    passkeys: required(env, 'LEDGER_WEB_PASSKEYS'),
  }
  if (new URL(cfg.origin).hostname !== cfg.rpId) throw new Error('LEDGER_WEB_ORIGIN must be on the host LEDGER_WEB_RP_ID names')
  // ledger makes a new, empty database at any path it's given; a mistyped path would show an empty board and keep
  // edits where nothing syncs them.
  if (!existsSync(cfg.db)) throw new Error(`LEDGER_WEB_DB names no file: ${cfg.db}`)
  return cfg
}
