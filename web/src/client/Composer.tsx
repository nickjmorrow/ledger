// New issue: a title, optional notes and the properties, in a dialog like the Mac app's NewIssueView. Enter in the
// title or Cmd/Ctrl-Enter anywhere creates it; Escape cancels.

import { type CSSProperties, useEffect, useRef, useState } from 'react'
import type { Board, IssueFields, Priority, Status } from '../shared/types.ts'
import { Dot } from './glyphs.tsx'
import { ApiError } from './api.ts'
import { PRIORITY_MENU, PRIORITY_TITLES, priorityName, STATUS_MENU, STATUS_TITLES, useActions } from './model.ts'
import { type ComposerText, keepAlive, rescueComposer } from './rescue.ts'

/** What the composer opens with; `text` is everything typed before the session ended, put back after sign-in. */
export type Draft = { status: Status; project: string | null; labels: string[]; text?: ComposerText }

export function Composer({ board, initial, onClose }: { board: Board; initial: Draft; onClose(): void }) {
  const { create } = useActions()
  const was = initial.text
  const [title, setTitle] = useState(was?.title ?? '')
  const [notes, setNotes] = useState(was?.notes ?? '')
  const [status, setStatus] = useState<Status>((was?.status as Status | undefined) ?? initial.status)
  const [priority, setPriority] = useState<Priority>(was ? (Number(was.priority) as Priority) : 0)
  const [project, setProject] = useState(was?.project ?? initial.project ?? '')
  const [cycle, setCycle] = useState(was?.cycle ?? (board.currentCycle === null ? '' : 'current'))
  const [due, setDue] = useState(was?.due ?? '')
  const [labels, setLabels] = useState<string[]>(was?.labels ?? initial.labels)
  const input = useRef<HTMLInputElement>(null)
  useEffect(() => input.current?.focus(), [])

  const save = () => {
    const t = title.trim()
    if (t === '') return
    const fields: IssueFields & { title: string } = { title: t, status, priority: priorityName(priority) }
    if (notes.trim() !== '') fields.description = notes
    if (project !== '') fields.project = project
    if (labels.length > 0) fields.labels = labels
    if (/^\d{4}-\d{2}-\d{2}$/.test(due) && Number(due.slice(0, 4)) >= 1900) fields.due = due
    fields.cycle = cycle === '' ? null : cycle === 'current' ? 'current' : Number(cycle)
    const text: ComposerText = { title, notes, status, priority: String(priority), project, cycle, due, labels }
    void create(fields).catch((err) => {
      // The session ended before this saved: the composer opens again with it after sign-in.
      if (err instanceof ApiError && err.status === 401) rescueComposer(text)
    })
    onClose()
  }

  return (
    // biome-ignore lint/a11y/noStaticElementInteractions: clicking the dimmed backdrop cancels; Escape does the same from the keyboard
    <div
      className="backdrop"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose()
      }}
    >
      <form
        className="composer"
        role="dialog"
        aria-label="New issue"
        onSubmit={(e) => {
          e.preventDefault()
          save()
        }}
        onKeyDown={(e) => {
          if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) {
            e.preventDefault()
            save()
          }
        }}
      >
        <div className="role-headline">New issue</div>
        <input
          ref={input}
          className="composer-title"
          aria-label="Issue title"
          placeholder="Issue title"
          value={title}
          onChange={(e) => {
            keepAlive()
            setTitle(e.target.value)
          }}
        />
        <textarea
          className="composer-notes"
          aria-label="Notes"
          placeholder="Add notes (Markdown)"
          rows={3}
          value={notes}
          onChange={(e) => {
            keepAlive()
            setNotes(e.target.value)
          }}
        />
        <div className="dropdowns">
          <Dropdown label="Status" value={status} onChange={(v) => setStatus(v as Status)} options={STATUS_MENU.map((s) => [s, STATUS_TITLES[s]])} />
          <Dropdown
            label="Priority"
            value={String(priority)}
            onChange={(v) => setPriority(Number(v) as Priority)}
            options={PRIORITY_MENU.map((p) => [String(p), PRIORITY_TITLES[p]])}
          />
          <Dropdown
            label="Project"
            value={project}
            onChange={setProject}
            options={[['', 'None'], ...board.projects.map((p): [string, string] => [p.name, p.name])]}
          />
          <Dropdown
            label="Cycle"
            value={cycle}
            onChange={setCycle}
            options={[
              ...board.cycles.map((c): [string, string] => [
                c.number === board.currentCycle ? 'current' : String(c.number),
                `Cycle ${c.number}${c.number === board.currentCycle ? ' (current)' : ''}`,
              ]),
              ['', 'None'],
            ]}
          />
          <label className="dropdown">
            <span>Due</span>
            <input type="date" aria-label="Due" value={due} onChange={(e) => setDue(e.target.value)} />
          </label>
        </div>
        {board.labels.length > 0 && (
          <div className="label-toggles" role="group" aria-label="Labels">
            {board.labels.map((l) => {
              const on = labels.includes(l.name)
              return (
                <button
                  key={l.id}
                  type="button"
                  className={`filter-chip outlined label-toggle${on ? ' on' : ''}`}
                  aria-pressed={on}
                  style={{ '--tone': l.color } as CSSProperties}
                  onClick={() => setLabels(on ? labels.filter((n) => n !== l.name) : [...labels, l.name])}
                >
                  <Dot color={l.color} />
                  {l.name}
                </button>
              )
            })}
          </div>
        )}
        <div className="composer-actions">
          <button type="button" className="button-secondary compact plain" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="button-primary compact" disabled={title.trim() === ''}>
            Create issue
          </button>
        </div>
      </form>
    </div>
  )
}

/** SharedUI's Dropdown: a dim title and the accent value with an up-down chevron, on the field color. */
function Dropdown({ label, value, options, onChange }: { label: string; value: string; options: [string, string][]; onChange(v: string): void }) {
  return (
    <label className="dropdown">
      <span>{label}</span>
      <select aria-label={label} value={value} onChange={(e) => onChange(e.target.value)}>
        {options.map(([v, t]) => (
          <option key={v} value={v}>
            {t}
          </option>
        ))}
      </select>
      <span className="updown" aria-hidden="true">
        ↕
      </span>
    </label>
  )
}
