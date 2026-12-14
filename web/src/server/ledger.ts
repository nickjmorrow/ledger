// The only place that runs the `ledger` CLI. Every read and write of the hub's database goes through here.

import { execFile } from 'node:child_process'

export class LedgerError extends Error {
  override name = 'LedgerError'
  /** ledger's exit code. */
  code: number | null
  /** The subcommand that failed ("issue edit"); safe to log, unlike the message, which can quote issue text. */
  subcommand: string
  /** ledger refused the request itself (bad value, unknown issue or name), so the message is for the person. */
  refused: boolean
  constructor(message: string, code: number | null = null, subcommand = '', refused = false) {
    super(message)
    this.code = code
    this.subcommand = subcommand
    this.refused = refused
  }
}

/** `args` are the subcommand and server-written options; `ref`, from a request, goes after `--` as the one positional. */
export type Ledger = (args: string[], ref?: string) => Promise<unknown>

/**
 * A runner for `ledger <args> --db <db> --device <device>`, returning parsed JSON. The database is always named,
 * so a missing setting can never fall back to the CLI's default (the Mac app's own database). Request input only
 * ever reaches the CLI as the value of a `--name=value` option or inside `--json`, never as a bare argument, so it
 * can't be read as an option. A non-zero exit, a timeout or output that isn't JSON throws LedgerError.
 */
export function makeLedger(bin: string, db: string, device: string): Ledger {
  if (!db) throw new Error('makeLedger needs a database path')
  return (args, ref) => {
    const subcommand = args
      .filter((a) => !a.startsWith('-'))
      .slice(0, 2)
      .join(' ')
    const argv = [...args, `--db=${db}`, `--device=${device}`, ...(ref === undefined ? [] : ['--', ref])]
    return new Promise((resolve, reject) => {
      execFile(bin, argv, { timeout: 30_000, maxBuffer: 64 * 1024 * 1024, env: { PATH: process.env.PATH ?? '' } }, (err, stdout, stderr) => {
        if (err) {
          // A failure is {"error": "...", "refused": true} on stderr; without "refused" it is a fault, not the request.
          let parsed: { error?: unknown; refused?: unknown } = {}
          try {
            parsed = JSON.parse(stderr)
          } catch {}
          const message = parsed?.error
          reject(
            new LedgerError(
              err.killed ? `ledger ${subcommand} timed out` : typeof message === 'string' ? message : `ledger ${subcommand} failed`,
              typeof err.code === 'number' ? err.code : null,
              subcommand,
              parsed?.refused === true && !err.killed,
            ),
          )
          return
        }
        try {
          resolve(stdout.trim() === '' ? null : JSON.parse(stdout))
        } catch {
          reject(new LedgerError(`ledger ${subcommand} printed something that is not JSON`, null, subcommand))
        }
      })
    })
  }
}
