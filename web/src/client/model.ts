// The board and what the screens read from it: grouping, sorting and dates the way the Ledger apps show them, and
// edits that show at once and then go through the write queue.

import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useCallback } from 'react'
import { type Board, type Cycle, type Issue, type IssueFields, PRIORITY_NAMES, type Priority, type Status } from '../shared/types.ts'
import { ApiError, api } from './api.ts'
import { rescueEdit } from './rescue.ts'
import type { ListRoute } from './router.ts'
import { useWrites } from './writes.tsx'

export const BOARD = ['board'] as const
export const useBoard = () => useQuery({ queryKey: BOARD, queryFn: api.board })

/** The list's shape: open work first (Today, Todo, Inbox), finished work last. */
export const GROUP_ORDER: Status[] = ['today', 'todo', 'inbox', 'done', 'canceled', 'duplicate']
export const COLLAPSED_BY_DEFAULT: Status[] = ['done', 'canceled', 'duplicate']
export const STATUS_TITLES: Record<Status, string> = {
  inbox: 'Inbox',
  todo: 'Todo',
  today: 'Today',
  done: 'Done',
  canceled: 'Canceled',
  duplicate: 'Duplicate',
}
export const STATUS_MENU: Status[] = ['inbox', 'todo', 'today', 'done', 'canceled', 'duplicate']
export const PRIORITY_TITLES = ['No priority', 'Urgent', 'High', 'Medium', 'Low'] as const
/** The priority menu's order: urgent first, none last. */
export const PRIORITY_MENU: Priority[] = [1, 2, 3, 4, 0]
export const isClosed = (s: Status) => s === 'done' || s === 'canceled' || s === 'duplicate'

const number = (i: Issue) => Number(i.identifier.replace(/^\D+-/, '')) || Number.MAX_SAFE_INTEGER
const rank = (p: Priority) => (p === 0 ? 5 : p)

/** Open: priority (urgent first, none last), then the stored order, then newest. Closed: most recently finished first. */
export function sorted(issues: Issue[], closed: boolean): Issue[] {
  return [...issues].sort((a, b) => {
    if (closed) {
      const x = a.completedAt ?? a.canceledAt ?? a.createdAt
      const y = b.completedAt ?? b.canceledAt ?? b.createdAt
      return x !== y ? (x > y ? -1 : 1) : number(b) - number(a)
    }
    if (rank(a.priority) !== rank(b.priority)) return rank(a.priority) - rank(b.priority)
    if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder
    return number(b) - number(a)
  })
}

export type Group = { status: Status; issues: Issue[] }
export function group(issues: Issue[]): Group[] {
  return GROUP_ORDER.map((status) => ({
    status,
    issues: sorted(
      issues.filter((i) => i.status === status),
      isClosed(status),
    ),
  })).filter((g) => g.issues.length > 0)
}

export function issuesFor(board: Board, list: ListRoute): Issue[] {
  switch (list.name) {
    case 'cycle':
      return board.issues.filter((i) => i.cycle !== null && i.cycle === board.currentCycle)
    case 'inbox':
      return board.issues.filter((i) => i.status === 'inbox')
    case 'today':
      return board.issues.filter((i) => i.status === 'today')
    case 'project':
      return board.issues.filter((i) => i.project === list.project)
    case 'label':
      return board.issues.filter((i) => i.labelNames.includes(list.label))
    default:
      return board.issues
  }
}

export const listTitle = (list: ListRoute): string =>
  ({ cycle: 'Current Cycle', inbox: 'Inbox', today: 'Today', all: 'All Issues', search: 'Search' })[list.name as string] ??
  (list.name === 'project' ? list.project : list.name === 'label' ? list.label : '')

export const children = (board: Board, issue: Issue) => board.issues.filter((i) => i.parent === issue.identifier)
export const findIssue = (board: Board, ref: string) => board.issues.find((i) => i.identifier === ref || i.id === ref)
/** The ref an issue's URL uses: its number, or its id until the hub has numbered it. */
export const issueRef = (i: Issue) => (i.identifier.endsWith('-?') ? i.id : i.identifier)

// Days are local calendar days, as the apps keep them ("yyyy-MM-dd").
export function today(now = new Date()): string {
  const p = (n: number) => String(n).padStart(2, '0')
  return `${now.getFullYear()}-${p(now.getMonth() + 1)}-${p(now.getDate())}`
}
const dayDate = (day: string) => {
  const [y, m, d] = day.split('-').map(Number)
  return new Date(y!, (m ?? 1) - 1, d ?? 1)
}
const shift = (day: string, by: number) => {
  const d = dayDate(day)
  d.setDate(d.getDate() + by)
  return today(d)
}

/** "Today", "Tomorrow", "Yesterday", else "Nov 5" (with the year when it isn't this one). */
export function dueLabel(day: string, now = today()): string {
  if (day === now) return 'Today'
  if (day === shift(now, 1)) return 'Tomorrow'
  if (day === shift(now, -1)) return 'Yesterday'
  const d = dayDate(day)
  const sameYear = d.getFullYear() === dayDate(now).getFullYear()
  return d.toLocaleDateString('en-US', sameYear ? { month: 'short', day: 'numeric' } : { month: 'short', day: 'numeric', year: 'numeric' })
}
export const isOverdue = (i: Issue, now = today()) => i.dueDate !== null && !isClosed(i.status) && i.dueDate < now

/** A cycle's days, its end exclusive as stored: "Dec 14 – Dec 27". */
export function cycleRange(c: Cycle): string {
  const f = (day: string) => dayDate(day).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
  return `${f(c.startsAt)} – ${f(shift(c.endsAt, -1))}`
}

/** What changing a field looks like on the issue, shown before the server answers. */
function localPatch(board: Board, fields: IssueFields): Partial<Issue> {
  const out: Partial<Issue> = {}
  if (fields.title !== undefined) out.title = fields.title
  if (fields.description !== undefined) out.description = fields.description
  if (fields.status !== undefined) out.status = fields.status
  if (fields.priority !== undefined) out.priority = PRIORITY_NAMES.indexOf(fields.priority) as Priority
  if (fields.due !== undefined) out.dueDate = fields.due
  if (fields.labels !== undefined) {
    out.labelNames = fields.labels
    out.labels = fields.labels.map((n) => board.labels.find((l) => l.name === n)?.id ?? n)
  }
  if (fields.project !== undefined) out.project = fields.project
  if (fields.parent !== undefined) out.parent = fields.parent
  if (fields.cycle !== undefined) out.cycle = fields.cycle === 'current' ? board.currentCycle : fields.cycle
  return out
}

/** Edits and creates through the write queue. An edit shows at once; the board is refetched when the queue empties. */
export function useActions() {
  const client = useQueryClient()
  const { run } = useWrites()
  const edit = useCallback(
    (issue: Issue, fields: IssueFields) => {
      const board = client.getQueryData<Board>(BOARD)
      if (board) {
        void client.cancelQueries({ queryKey: BOARD })
        const patch = localPatch(board, fields)
        client.setQueryData<Board>(BOARD, { ...board, issues: board.issues.map((i) => (i.id === issue.id ? { ...i, ...patch } : i)) })
      }
      void run(() => api.edit(issue.id, fields)).catch((err) => {
        // The session ended before this saved: keep the typed text for the editor to show again after sign-in.
        if (err instanceof ApiError && err.status === 401 && (fields.title !== undefined || fields.description !== undefined))
          rescueEdit(issue.id, { title: fields.title, description: fields.description })
      })
    },
    [client, run],
  )
  const create = useCallback((fields: IssueFields & { title: string }) => run(() => api.create(fields)), [run])
  return { edit, create }
}

export const priorityName = (p: Priority) => PRIORITY_NAMES[p]
