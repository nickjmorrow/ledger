// One issue, in a panel at the right: editable title and Markdown description, the property cards, sub-issues with
// an add row, and Mark Complete. Like the apps' IssueDetailView.

import { type CSSProperties, type ReactNode, type RefObject, useEffect, useRef, useState } from 'react'
import type { Board, Issue, IssueFields, Priority, Status } from '../shared/types.ts'
import { Dot, Icon, PriorityGlyph, StatusGlyph } from './glyphs.tsx'
import { Markdown } from './markdown.tsx'
import { clearEdit, keepAlive, peekEdit } from './rescue.ts'
import {
  children,
  dueLabel,
  findIssue,
  isClosed,
  isOverdue,
  issueRef,
  PRIORITY_MENU,
  PRIORITY_TITLES,
  priorityName,
  STATUS_MENU,
  STATUS_TITLES,
  useActions,
} from './model.ts'
import { go, issuePath } from './router.ts'

export function IssuePanel({ board, issueRef: ref, onClose }: { board: Board; issueRef: string; onClose(): void }) {
  const issue = findIssue(board, ref)
  return (
    <aside className="panel" aria-label="Issue">
      <div className="panel-bar">
        {issue && <span className="chip accent figure">{issue.identifier}</span>}
        {issue?.labelNames.map((name) => (
          <LabelChip key={name} board={board} name={name} />
        ))}
        <button type="button" className="icon-button quiet close" aria-label="Close (Escape)" title="Close (Escape)" onClick={onClose}>
          <Icon name="close" />
        </button>
      </div>
      {issue ? (
        <Detail key={issue.id} board={board} issue={issue} />
      ) : (
        <div className="empty-state">
          <div className="role-headline title">Issue not found</div>
          <div>It may have been archived or deleted on another device.</div>
        </div>
      )}
    </aside>
  )
}

const LabelChip = ({ board, name }: { board: Board; name: string }) => (
  <span className="chip label-chip" style={{ '--tone': board.labels.find((l) => l.name === name)?.color ?? 'var(--color-dim)' } as CSSProperties}>
    {name}
  </span>
)

/**
 * A text draft that follows the issue until it's being edited. Text rescued from a save the session ended under starts
 * as the draft, in edit mode, so it shows again after sign-in.
 */
function useDraft(issueId: string, field: 'title' | 'description', value: string): [string, (v: string) => void, boolean, (on: boolean) => void] {
  const [rescued] = useState(() => peekEdit(issueId, field))
  const [draft, setDraft] = useState(rescued ?? value)
  const [editing, setEditing] = useState(rescued !== undefined)
  useEffect(() => {
    if (rescued !== undefined) clearEdit(issueId, field)
  }, [issueId, field, rescued])
  useEffect(() => {
    if (!editing) setDraft(value)
  }, [value, editing])
  const type = (v: string) => {
    keepAlive()
    setDraft(v)
  }
  return [draft, type, editing, setEditing]
}

function Detail({ board, issue }: { board: Board; issue: Issue }) {
  const { edit, create } = useActions()
  const set = (fields: IssueFields) => edit(issue, fields)
  return (
    <div className="panel-body">
      <Title issue={issue} onSave={(title) => set({ title })} />
      <Description issue={issue} onSave={(description) => set({ description })} />
      <hr />
      <Properties board={board} issue={issue} set={set} />
      <SubIssues
        board={board}
        issue={issue}
        onAdd={(title) => void create({ title, status: 'todo', parent: issue.identifier, project: issue.project }).catch(() => {})}
      />
      <div className="actions">
        {issue.status === 'done' ? (
          <button type="button" className="button-secondary compact" onClick={() => set({ status: 'todo' })}>
            <Icon name="reopen" />
            Reopen
          </button>
        ) : (
          <button type="button" className="button-primary compact" onClick={() => set({ status: 'done' })}>
            <Icon name="check" />
            Mark Complete
          </button>
        )}
        {!isClosed(issue.status) && (
          <button type="button" className="button-secondary compact quiet" onClick={() => set({ status: 'canceled' })}>
            Cancel issue
          </button>
        )}
      </div>
    </div>
  )
}

function Title({ issue, onSave }: { issue: Issue; onSave(t: string): void }) {
  const [draft, setDraft, editing, setEditing] = useDraft(issue.id, 'title', issue.title)
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutoHeight(ref, draft)
  const save = () => {
    setEditing(false)
    const clean = draft.replace(/\s+/g, ' ').trim()
    if (clean === '') setDraft(issue.title)
    else if (clean !== issue.title) onSave(clean)
  }
  return (
    <textarea
      ref={ref}
      className="issue-title edit-highlight"
      aria-label="Title"
      rows={1}
      autoFocus={editing}
      value={draft}
      onFocus={() => setEditing(true)}
      onChange={(e) => setDraft(e.target.value)}
      onBlur={save}
      onKeyDown={(e) => {
        if (e.key === 'Enter') {
          e.preventDefault()
          e.currentTarget.blur()
        }
      }}
    />
  )
}

function useAutoHeight(ref: RefObject<HTMLTextAreaElement | null>, value: string) {
  // biome-ignore lint/correctness/useExhaustiveDependencies: the height follows the text
  useEffect(() => {
    const el = ref.current
    if (!el) return
    el.style.height = 'auto'
    el.style.height = `${el.scrollHeight}px`
  }, [ref, value])
}

function Description({ issue, onSave }: { issue: Issue; onSave(d: string): void }) {
  const [draft, setDraft, editing, setEditing] = useDraft(issue.id, 'description', issue.description)
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutoHeight(ref, editing || draft.trim() === '' ? draft : '')
  if (!editing && issue.description.trim() !== '')
    return (
      // Not a <button>: the description holds links, which open on their own without starting an edit.
      <div
        className="description edit-highlight"
        role="button"
        tabIndex={0}
        title="Edit the description"
        onClick={(e) => {
          if (!(e.target as Element).closest('a')) setEditing(true)
        }}
        onKeyDown={(e) => {
          if (e.target !== e.currentTarget || (e.key !== 'Enter' && e.key !== ' ')) return
          e.preventDefault()
          setEditing(true)
        }}
      >
        <Markdown text={issue.description} />
      </div>
    )
  return (
    <textarea
      ref={ref}
      className="description-editor field"
      aria-label="Description"
      placeholder="Add a description"
      autoFocus={editing}
      value={draft}
      onFocus={() => setEditing(true)}
      onChange={(e) => setDraft(e.target.value)}
      onBlur={() => {
        setEditing(false)
        if (draft !== issue.description) onSave(draft)
      }}
    />
  )
}

function Row({ label, children: control }: { label: string; children: ReactNode }) {
  return (
    <div className="row prop">
      <span className="prop-label">{label}</span>
      <span className="prop-value">{control}</span>
    </div>
  )
}

/** A native menu drawn as SharedUI's PickerRow value: the accent text and an up-down chevron. */
function Picker<T extends string>({
  label,
  value,
  options,
  onChange,
}: {
  label: string
  value: T
  options: { value: T; title: string }[]
  onChange(v: T): void
}) {
  return (
    <span className="picker">
      <select aria-label={label} value={value} onChange={(e) => onChange(e.target.value as T)}>
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.title}
          </option>
        ))}
      </select>
      <span className="updown" aria-hidden="true">
        ↕
      </span>
    </span>
  )
}

function Properties({ board, issue, set }: { board: Board; issue: Issue; set(f: IssueFields): void }) {
  const current = board.currentCycle
  const cycles = board.cycles.map((c) => ({
    value: String(c.number),
    title: `Cycle ${c.number}${c.number === current ? ' (current)' : current !== null && c.number > current ? ' (next)' : ''}`,
  }))
  if (issue.cycle !== null && !cycles.some((c) => c.value === String(issue.cycle))) cycles.push({ value: String(issue.cycle), title: `Cycle ${issue.cycle}` })
  const below = descendants(board, issue)
  const parents = board.issues
    .filter((i) => i.id !== issue.id && !below.has(i.identifier) && !i.identifier.endsWith('-?'))
    .sort((a, b) => Number(isClosed(a.status)) - Number(isClosed(b.status)) || b.createdAt.localeCompare(a.createdAt))
  const toggleLabel = (name: string) =>
    set({ labels: issue.labelNames.includes(name) ? issue.labelNames.filter((n) => n !== name) : [...issue.labelNames, name] })
  return (
    <div className="card rows props">
      <Row label="Status">
        <StatusGlyph status={issue.status} />
        <Picker<Status>
          label="Status"
          value={issue.status}
          options={STATUS_MENU.map((s) => ({ value: s, title: STATUS_TITLES[s] }))}
          onChange={(status) => set({ status })}
        />
      </Row>
      <Row label="Priority">
        <PriorityGlyph priority={issue.priority} />
        <Picker
          label="Priority"
          value={String(issue.priority)}
          options={PRIORITY_MENU.map((p) => ({ value: String(p), title: PRIORITY_TITLES[p] }))}
          onChange={(p) => set({ priority: priorityName(Number(p) as Priority) })}
        />
      </Row>
      <Row label="Labels">
        <span className="label-toggles" role="group" aria-label="Labels">
          {board.labels.map((l) => {
            const on = issue.labelNames.includes(l.name)
            return (
              <button
                key={l.id}
                type="button"
                className={`filter-chip outlined label-toggle${on ? ' on' : ''}`}
                aria-pressed={on}
                style={{ '--tone': l.color } as CSSProperties}
                onClick={() => toggleLabel(l.name)}
              >
                <Dot color={l.color} />
                {l.name}
              </button>
            )
          })}
          {board.labels.length === 0 && <span className="faint">No labels yet</span>}
        </span>
      </Row>
      <Row label="Project">
        {issue.project && <Dot color={board.projects.find((p) => p.name === issue.project)?.color ?? 'var(--color-dim)'} />}
        <Picker
          label="Project"
          value={issue.project ?? ''}
          options={[{ value: '', title: 'None' }, ...board.projects.map((p) => ({ value: p.name, title: p.name }))]}
          onChange={(p) => set({ project: p === '' ? null : p })}
        />
      </Row>
      <Row label="Cycle">
        <Picker
          label="Cycle"
          value={issue.cycle === null ? '' : String(issue.cycle)}
          options={[...cycles, { value: '', title: 'None' }]}
          onChange={(c) => set({ cycle: c === '' ? null : Number(c) })}
        />
      </Row>
      <Row label="Due date">
        {issue.dueDate && <span className={`due-text role-figure-small${isOverdue(issue) ? ' overdue' : ''}`}>{dueLabel(issue.dueDate)}</span>}
        <DueInput key={issue.id} due={issue.dueDate} onSave={(due) => set({ due })} />
        {issue.dueDate && (
          <button type="button" className="link clear" onClick={() => set({ due: null })}>
            Clear
          </button>
        )}
      </Row>
      <Row label="Parent">
        <Picker
          label="Parent"
          value={issue.parent ?? ''}
          options={[
            { value: '', title: 'No parent' },
            ...parents.map((p) => ({ value: p.identifier, title: `${p.identifier}  ${p.title}` })),
            // A parent that isn't on the board (archived) still shows as itself.
            ...(issue.parent !== null && !parents.some((p) => p.identifier === issue.parent) ? [{ value: issue.parent, title: issue.parent }] : []),
          ]}
          onChange={(p) => set({ parent: p === '' ? null : p })}
        />
      </Row>
    </div>
  )
}

/** Every issue under this one: its sub-issues, theirs, and so on. None of them can be its parent. */
function descendants(board: Board, issue: Issue): Set<string> {
  const found = new Set<string>()
  const queue = [issue.identifier]
  while (queue.length > 0) {
    const ref = queue.shift()!
    for (const i of board.issues)
      if (i.parent === ref && !found.has(i.identifier)) {
        found.add(i.identifier)
        queue.push(i.identifier)
      }
  }
  return found
}

/** A whole date from year 1900 on; the date field passes through partial years (0002, 0020, 0203) while one is typed. */
const wholeDate = (v: string) => /^\d{4}-\d{2}-\d{2}$/.test(v) && Number(v.slice(0, 4)) >= 1900

/** The due date, saved when the field is left or Enter is pressed, never while a date is half typed. */
function DueInput({ due, onSave }: { due: string | null; onSave(due: string | null): void }) {
  const [value, setValue] = useState(due ?? '')
  const [editing, setEditing] = useState(false)
  useEffect(() => {
    if (!editing) setValue(due ?? '')
  }, [due, editing])
  const commit = (input: HTMLInputElement) => {
    const v = input.value
    // A half-filled field reads as empty with badInput set: that is no date yet, not a cleared one.
    if (v === '' && input.validity.badInput) setValue(due ?? '')
    else if (v === '' && due !== null) onSave(null)
    else if (wholeDate(v) && v !== due) onSave(v)
    else if (v !== '' && !wholeDate(v)) setValue(due ?? '')
  }
  return (
    <input
      type="date"
      className="date-input"
      aria-label="Due date"
      min="1900-01-01"
      value={value}
      onFocus={() => setEditing(true)}
      onChange={(e) => setValue(e.target.value)}
      onBlur={(e) => {
        setEditing(false)
        commit(e.target)
      }}
      onKeyDown={(e) => {
        if (e.key === 'Enter') {
          e.preventDefault()
          commit(e.currentTarget)
        }
      }}
    />
  )
}

function SubIssues({ board, issue, onAdd }: { board: Board; issue: Issue; onAdd(title: string): void }) {
  const { edit } = useActions()
  const kids = children(board, issue).sort((a, b) => a.createdAt.localeCompare(b.createdAt))
  const [draft, setDraft] = useState('')
  return (
    <section className="sub-issues" aria-label="Sub-issues">
      <div className="sub-header">
        <h3 className="section-label role-label">Sub-issues</h3>
        {kids.length > 0 && (
          <span className="accent role-figure-small">
            {kids.filter((k) => isClosed(k.status)).length} / {kids.length}
          </span>
        )}
      </div>
      <ul className="card rows">
        {kids.map((k) => {
          const path = issuePath(issueRef(k))
          return (
            <li key={k.id} className={`row sub${isClosed(k.status) ? ' done' : ''}`}>
              <button
                type="button"
                className="glyph-button"
                aria-label={k.status === 'done' ? `Reopen ${k.title}` : `Finish ${k.title}`}
                onClick={() => edit(k, { status: k.status === 'done' ? 'todo' : 'done' })}
              >
                <StatusGlyph status={k.status} />
              </button>
              <a href={path} onClick={go(path)}>
                <span className="title">{k.title}</span>
                <span className="role-figure-small faint">{k.identifier}</span>
              </a>
            </li>
          )
        })}
        <li className="row sub add">
          <Icon name="plus" />
          <input
            aria-label="Add sub-issue"
            placeholder="Add sub-issue"
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key !== 'Enter') return
              const t = draft.trim()
              if (t === '') return
              onAdd(t)
              setDraft('')
            }}
          />
        </li>
      </ul>
    </section>
  )
}
