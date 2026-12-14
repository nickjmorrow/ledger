// The issue lists: a page header (the cycle's dates and progress on Current Cycle), then the issues in one card per
// status under a collapsible SectionLabel, in compact rows like the Mac app's.

import { useQuery } from '@tanstack/react-query'
import type { CSSProperties } from 'react'
import type { Board, Issue, Status } from '../shared/types.ts'
import { api } from './api.ts'
import { Dot, Icon, PriorityGlyph, StatusGlyph } from './glyphs.tsx'
import { children, cycleRange, dueLabel, group, isClosed, isOverdue, issueRef, issuesFor, listTitle, STATUS_TITLES, today } from './model.ts'
import { go, issuePath, type ListRoute } from './router.ts'

type ListProps = {
  board: Board
  list: ListRoute
  openIssue: string | null
  collapsed: Set<Status>
  onToggle(s: Status): void
  onNew(status?: Status): void
}

export function ListScreen(props: ListProps) {
  const { board, list } = props
  if (list.name === 'search') return <SearchScreen {...props} query={list.query} />
  const issues = issuesFor(board, list)
  const cycle = list.name === 'cycle' ? board.cycles.find((c) => c.number === board.currentCycle) : undefined
  return (
    <>
      {cycle ? (
        <CycleHeader board={board} cycleNumber={cycle.number} range={cycleRange(cycle)} onNew={() => props.onNew()} />
      ) : (
        <PageHeader overline={`${issues.length} ${issues.length === 1 ? 'issue' : 'issues'}`} title={listTitle(list)} onNew={() => props.onNew()} />
      )}
      <Groups
        {...props}
        issues={issues}
        empty={list.name === 'inbox' ? 'Inbox is empty. New issues land here until you sort them.' : 'Nothing here yet. Press C to add an issue.'}
      />
    </>
  )
}

function SearchScreen(props: ListProps & { query: string }) {
  const q = useQuery({ queryKey: ['search', props.query], queryFn: () => api.search(props.query), enabled: props.query.trim() !== '' })
  const found = q.data ?? []
  return (
    <>
      <PageHeader overline={q.isFetching ? 'Searching…' : `${found.length} ${found.length === 1 ? 'match' : 'matches'}`} title={`“${props.query}”`} />
      {q.error ? (
        <p className="notice warning">
          <span>Couldn't search just now: {q.error.message}</span>
        </p>
      ) : (
        !q.isPending && <Groups {...props} issues={found} empty="No issue has those words." />
      )}
    </>
  )
}

function NewButton({ onNew }: { onNew?(): void }) {
  if (!onNew) return null
  return (
    <button type="button" className="button-primary compact capsule new-issue" onClick={onNew} title="New issue (C)">
      <Icon name="plus" />
      New issue
    </button>
  )
}

function PageHeader({ overline, title, onNew }: { overline: string; title: string; onNew?(): void }) {
  return (
    <header className="page-header">
      <div className="overline role-label">
        <span>{overline}</span>
      </div>
      <div className="title-row">
        <h1 className="page-title">{title}</h1>
        <NewButton onNew={onNew} />
      </div>
    </header>
  )
}

function CycleHeader({ board, cycleNumber, range, onNew }: { board: Board; cycleNumber: number; range: string; onNew(): void }) {
  const mine = board.issues.filter((i) => i.cycle === cycleNumber && i.status !== 'canceled' && i.status !== 'duplicate')
  const done = mine.filter((i) => i.status === 'done').length
  return (
    <header className="page-header">
      <div className="overline role-label">
        <span>
          Cycle {cycleNumber} · {range}
        </span>
        <span className="accent figure">
          {done} of {mine.length} done
        </span>
      </div>
      <div className="title-row">
        <h1 className="page-title">Current Cycle</h1>
        <NewButton onNew={onNew} />
      </div>
      <div
        className="progress-line"
        role="progressbar"
        aria-label={`${done} of ${mine.length} done`}
        aria-valuenow={done}
        aria-valuemin={0}
        aria-valuemax={mine.length}
      >
        <i style={{ width: `${(100 * done) / Math.max(mine.length, 1)}%` }} />
      </div>
    </header>
  )
}

function Groups({ board, list, issues, openIssue, collapsed, onToggle, onNew, empty }: ListProps & { issues: Issue[]; empty: string }) {
  const groups = group(issues)
  if (groups.length === 0)
    return (
      <div className="empty-state">
        <div className="role-headline title">Nothing here</div>
        <div>{empty}</div>
      </div>
    )
  return (
    <div className="groups">
      {groups.map((g) => {
        const open = !collapsed.has(g.status)
        return (
          <section key={g.status} className="group" aria-label={STATUS_TITLES[g.status]}>
            <div className="group-header">
              <button type="button" className="section-label role-label" aria-expanded={open} onClick={() => onToggle(g.status)}>
                <Icon name="chevron" className={open ? 'chevron open' : 'chevron'} />
                {STATUS_TITLES[g.status]}
                <span className="count role-figure-small">{g.issues.length}</span>
              </button>
              {list.name !== 'search' && (
                <button
                  type="button"
                  className="add-in-group"
                  aria-label={`New ${STATUS_TITLES[g.status]} issue`}
                  title={`New ${STATUS_TITLES[g.status]} issue`}
                  onClick={() => onNew(g.status)}
                >
                  <Icon name="plus" />
                </button>
              )}
            </div>
            {open && (
              <ul className="card rows issue-rows">
                {g.issues.map((i) => (
                  <IssueRow key={i.id} board={board} issue={i} selected={openIssue === i.identifier || openIssue === i.id} />
                ))}
              </ul>
            )}
          </section>
        )
      })}
    </div>
  )
}

function IssueRow({ board, issue, selected }: { board: Board; issue: Issue; selected: boolean }) {
  const kids = children(board, issue)
  const labels = issue.labelNames.map((name) => board.labels.find((l) => l.name === name) ?? { id: name, name, color: 'var(--color-dim)' })
  const now = today()
  const path = issuePath(issueRef(issue))
  return (
    <li className={`issue-row${selected ? ' selected' : ''}${isClosed(issue.status) ? ' closed' : ''}`}>
      <a href={path} onClick={go(path)} aria-current={selected ? 'true' : undefined}>
        <PriorityGlyph priority={issue.priority} />
        <span className="identifier role-figure-small">{issue.identifier}</span>
        <StatusGlyph status={issue.status} />
        <span className="title">{issue.title}</span>
        <span className="meta">
          {labels.slice(0, 3).map((l) => (
            <span key={l.id} className="chip label-chip" style={{ '--tone': l.color } as CSSProperties}>
              {l.name}
            </span>
          ))}
          {labels.length > 3 && <span className="role-figure-small faint">+{labels.length - 3}</span>}
          {kids.length > 0 && (
            <span className="sub-count role-figure-small">
              <Icon name="subissue" />
              {kids.length} sub-issue{kids.length === 1 ? '' : 's'}
            </span>
          )}
          {issue.project && (
            <span className="project role-caption">
              <Dot color={board.projects.find((p) => p.name === issue.project)?.color ?? 'var(--color-dim)'} />
              {issue.project}
            </span>
          )}
          {issue.dueDate && <span className={`due role-figure-small${isOverdue(issue, now) ? ' overdue' : ''}`}>{dueLabel(issue.dueDate, now)}</span>}
        </span>
      </a>
    </li>
  )
}
