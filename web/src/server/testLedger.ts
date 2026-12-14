// A throwaway database for tests and the browser checks, seeded through ledger itself with made-up issues.
// Never touches a real database: the path is a fresh temporary folder, always passed to the CLI.

import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { type Ledger, makeLedger } from './ledger.ts'

export const LEDGER_BIN = process.env.LEDGER_BIN || join(import.meta.dirname, '../../../CLI/.build/release/ledger')

type Seed = { title: string; status?: string; priority?: string; labels?: string[]; project?: string; due?: string; parent?: number; description?: string }

const SEED: Seed[] = [
  { title: 'Water the ferns', status: 'today', priority: 'high', labels: ['Home'], project: 'Garden' },
  { title: 'Renew the library card', status: 'today', labels: ['Errands'] },
  { title: 'Plan the spring beds', status: 'todo', priority: 'medium', project: 'Garden', description: 'Tomatoes by the **fence**, herbs by the door.' },
  { title: 'Buy seed packets', status: 'todo', labels: ['Errands'], project: 'Garden', parent: 3 },
  { title: 'Sketch the bed layout', status: 'done', project: 'Garden', parent: 3 },
  { title: 'Fix the bike chain', status: 'inbox', priority: 'low' },
  { title: 'Write the release notes', status: 'todo', priority: 'urgent', labels: ['Work'], due: '2030-01-15' },
  { title: 'Return the borrowed ladder', status: 'canceled' },
]

export async function makeTestLedger(): Promise<{ dir: string; db: string; ledger: Ledger; cleanup(): void }> {
  const dir = mkdtempSync(join(tmpdir(), 'ledger-web-test-'))
  const db = join(dir, 'ledger.sqlite')
  const ledger = makeLedger(LEDGER_BIN, db, 'hub')
  const cleanup = () => rmSync(dir, { recursive: true, force: true })
  try {
    for (const [name, color] of [
      ['Home', '#7aa7ff'],
      ['Errands', '#ffc83d'],
      ['Work', '#c79bff'],
    ])
      await ledger(['label', 'put', `--color=${color}`], name)
    await ledger(['project', 'put'], 'Garden')
    for (const s of SEED) {
      const fields = { ...s, parent: s.parent === undefined ? undefined : `MOR-${s.parent}` }
      await ledger(['issue', 'create', `--json=${JSON.stringify(fields)}`])
    }
  } catch (err) {
    cleanup()
    throw err
  }
  return { dir, db, ledger, cleanup }
}
