// The JSON the server sends and accepts. Issues, labels, projects and cycles are the `ledger` CLI's own JSON, passed
// through unchanged; the server only gathers them and checks what comes in.

export type Status = 'inbox' | 'todo' | 'today' | 'done' | 'canceled' | 'duplicate'
export const STATUSES: Status[] = ['inbox', 'todo', 'today', 'done', 'canceled', 'duplicate']

/** 0 none, 1 urgent, 2 high, 3 medium, 4 low (Linear's order). */
export type Priority = 0 | 1 | 2 | 3 | 4
export const PRIORITY_NAMES = ['none', 'urgent', 'high', 'medium', 'low'] as const
export type PriorityName = (typeof PRIORITY_NAMES)[number]

export type Issue = {
  id: string
  /** MOR-n; MOR-? until the hub has numbered it (never on the hub itself). */
  identifier: string
  title: string
  description: string
  status: Status
  priority: Priority
  /** yyyy-MM-dd */
  dueDate: string | null
  /** The parent's identifier (MOR-n), or null. */
  parent: string | null
  cycle: number | null
  cycleId: string | null
  project: string | null
  projectId: string | null
  /** Label ids, and their names in the same order. */
  labels: string[]
  labelNames: string[]
  sortOrder: number
  createdAt: string
  startedAt?: string | null
  completedAt?: string | null
  canceledAt?: string | null
}

export type Label = { id: string; name: string; color: string }
export type Project = { id: string; name: string; color: string; description: string; status: string }
export type Cycle = { id: string; number: number; startsAt: string; endsAt: string }

/** Everything the page draws from, in one read: the issues that aren't archived, and what they refer to. */
export type Board = {
  issues: Issue[]
  labels: Label[]
  projects: Project[]
  /** Newest first. */
  cycles: Cycle[]
  /** The cycle today falls in. */
  currentCycle: number | null
}

/**
 * A new issue, or the fields to change on one. Names, not ids, for labels and projects (as the CLI takes them);
 * `parent` is an issue's id or identifier; null or "none" clears a field. Unknown keys are refused.
 */
export type IssueFields = {
  title?: string
  description?: string
  status?: Status
  priority?: PriorityName
  due?: string | null
  labels?: string[]
  project?: string | null
  parent?: string | null
  cycle?: number | 'current' | null
}

export type ApiError = { error: string }
