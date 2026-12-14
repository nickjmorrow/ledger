// What the API does, in terms of ledger commands. Request bodies are checked here, field by field, before any of
// them reaches the CLI.

import { type Board, type Cycle, type Issue, type IssueFields, type Label, PRIORITY_NAMES, type Project, STATUSES } from '../shared/types.ts'
import type { Ledger } from './ledger.ts'

export class BadRequest extends Error {
  override name = 'BadRequest'
}

const MAX_TITLE = 500
const MAX_DESCRIPTION = 100_000
const MAX_NAME = 200
const MAX_LABELS = 50
const DAY = /^\d{4}-\d{2}-\d{2}$/
/** A real day as YYYY-MM-DD (not 2026-02-30). */
function isDay(s: string): boolean {
  const t = Date.parse(`${s}T00:00:00Z`)
  return DAY.test(s) && !Number.isNaN(t) && new Date(t).toISOString().startsWith(s)
}
// MOR-12, or an id (a UUID, or linear-<uuid> for imported issues). Never starts with "-".
const ISSUE_REF = /^[A-Za-z0-9][A-Za-z0-9-]{0,79}$/
const ALL_ISSUES = '100000'

function text(value: unknown, field: string, max: number, required = false): string {
  if (typeof value !== 'string') throw new BadRequest(`${field} must be text`)
  if (value.length > max) throw new BadRequest(`${field} is too long`)
  if (required && value.trim() === '') throw new BadRequest(`${field} can't be empty`)
  return value
}

/** The checked fields, in the keys `ledger issue create|edit --json` takes. */
export function issueJSON(body: Record<string, unknown>, creating: boolean): Record<string, unknown> {
  const allowed = new Set(['title', 'description', 'status', 'priority', 'due', 'labels', 'project', 'parent', 'cycle'])
  for (const key of Object.keys(body)) if (!allowed.has(key)) throw new BadRequest(`unknown field ${key}`)
  const f = body as IssueFields & Record<string, unknown>
  const out: Record<string, unknown> = {}
  if (creating || f.title !== undefined) out.title = text(f.title, 'title', MAX_TITLE, true).trim()
  if (f.description !== undefined) out.description = text(f.description, 'description', MAX_DESCRIPTION)
  if (f.status !== undefined) {
    if (!STATUSES.includes(f.status)) throw new BadRequest('status is not one of the statuses')
    out.status = f.status
  }
  if (f.priority !== undefined) {
    if (!PRIORITY_NAMES.includes(f.priority)) throw new BadRequest('priority is not one of the priorities')
    out.priority = f.priority
  }
  if (f.due !== undefined) {
    if (f.due !== null && (typeof f.due !== 'string' || !isDay(f.due))) throw new BadRequest('due must be a real date YYYY-MM-DD, or null')
    out.due = f.due ?? 'none'
  }
  if (f.labels !== undefined) {
    if (!Array.isArray(f.labels) || f.labels.length > MAX_LABELS) throw new BadRequest('labels must be a list of label names')
    out.labels = f.labels.map((l) => text(l, 'a label', MAX_NAME, true))
  }
  if (f.project !== undefined) out.project = f.project === null ? 'none' : text(f.project, 'project', MAX_NAME, true)
  if (f.parent !== undefined) {
    if (f.parent !== null && (typeof f.parent !== 'string' || !ISSUE_REF.test(f.parent))) throw new BadRequest('parent must be an issue id')
    out.parent = f.parent ?? 'none'
  }
  if (f.cycle !== undefined) {
    if (f.cycle !== null && f.cycle !== 'current' && !(Number.isInteger(f.cycle) && f.cycle > 0)) throw new BadRequest('cycle must be a cycle number')
    out.cycle = f.cycle === null ? 'none' : String(f.cycle)
  }
  return out
}

function issueRef(id: string): string {
  if (!ISSUE_REF.test(id)) throw new BadRequest('that is not an issue id')
  return id
}

// The CLI leaves out a field that has no value; the page gets every field, null when empty.
const OPTIONAL = ['dueDate', 'parent', 'cycle', 'cycleId', 'project', 'projectId', 'startedAt', 'completedAt', 'canceledAt'] as const
function filled(issue: Issue): Issue {
  const out = { ...issue } as Record<string, unknown>
  for (const key of OPTIONAL) out[key] ??= null
  out.labels ??= []
  out.labelNames ??= []
  out.description ??= ''
  return out as Issue
}

export class Tracker {
  private ledger: Ledger
  constructor(ledger: Ledger) {
    this.ledger = ledger
  }

  async board(): Promise<Board> {
    const [issues, labels, projects, cycles, summary] = await Promise.all([
      this.ledger(['issue', 'list', `--limit=${ALL_ISSUES}`]),
      this.ledger(['label', 'list']),
      this.ledger(['project', 'list']),
      this.ledger(['cycle', 'list']),
      this.ledger(['summary']),
    ])
    const current = (summary as { cycle?: { number?: number } | null }).cycle?.number ?? null
    return {
      issues: (issues as Issue[]).map(filled),
      labels: labels as Label[],
      projects: projects as Project[],
      cycles: cycles as Cycle[],
      currentCycle: current,
    }
  }

  async search(q: unknown): Promise<Issue[]> {
    const words = text(q ?? '', 'q', MAX_NAME).trim()
    if (words === '') return []
    return ((await this.ledger(['issue', 'list', `--search=${words}`, '--limit=200'])) as Issue[]).map(filled)
  }

  async create(body: Record<string, unknown>): Promise<Issue> {
    return filled((await this.ledger(['issue', 'create', `--json=${JSON.stringify(issueJSON(body, true))}`])) as Issue)
  }

  async edit(id: string, body: Record<string, unknown>): Promise<Issue> {
    const fields = issueJSON(body, false)
    if (Object.keys(fields).length === 0) throw new BadRequest('nothing to change')
    return filled((await this.ledger(['issue', 'edit', `--json=${JSON.stringify(fields)}`], issueRef(id))) as Issue)
  }
}
