// The apps' SF Symbols drawn as small SVGs: status and priority glyphs, and line icons for the sidebar and buttons.
// Colors come from the theme's roles through CSS classes (theme.css), as the apps' Status.tint and Priority.tint.

import type { Priority, Status } from '../shared/types.ts'
import { PRIORITY_TITLES, STATUS_TITLES } from './model.ts'

export function StatusGlyph({ status }: { status: Status }) {
  return (
    <svg className={`glyph status-${status}`} viewBox="0 0 16 16" role="img" aria-label={STATUS_TITLES[status]}>
      {status === 'inbox' && (
        <path
          className="line"
          d="M2.5 9.5 4.3 3.6A1 1 0 0 1 5.3 3h5.4a1 1 0 0 1 1 .6l1.8 5.9V12a1 1 0 0 1-1 1h-9a1 1 0 0 1-1-1V9.5Zm0 0h3.2l.8 1.5h3l.8-1.5h3.2"
        />
      )}
      {status === 'todo' && <circle className="line" cx="8" cy="8" r="5.6" />}
      {status === 'today' && (
        <g>
          <circle className="fill" cx="8" cy="8" r="3.2" />
          <path className="line" d="M8 1.3v1.6M8 13.1v1.6M1.3 8h1.6M13.1 8h1.6M3.3 3.3l1.1 1.1M11.6 11.6l1.1 1.1M3.3 12.7l1.1-1.1M11.6 4.4l1.1-1.1" />
        </g>
      )}
      {status === 'done' && (
        <g>
          <circle className="fill" cx="8" cy="8" r="6.3" />
          <path className="cut" d="m5.2 8.2 1.9 1.9 3.8-4" />
        </g>
      )}
      {status === 'canceled' && <path className="line" d="M8 2.4a5.6 5.6 0 1 1 0 11.2A5.6 5.6 0 0 1 8 2.4Zm-2 3.6 4 4m0-4-4 4" />}
      {status === 'duplicate' && <path className="line" d="M8 2.4a5.6 5.6 0 1 1 0 11.2A5.6 5.6 0 0 1 8 2.4ZM5.6 6.8h4.8M5.6 9.2h4.8" />}
    </svg>
  )
}

const BARS: Partial<Record<Priority, number>> = { 2: 3, 3: 2, 4: 1 }

export function PriorityGlyph({ priority }: { priority: Priority }) {
  const lit = BARS[priority]
  return (
    <svg className={`glyph priority-${priority}`} viewBox="0 0 16 16" role="img" aria-label={PRIORITY_TITLES[priority]}>
      {priority === 0 && <path className="line" d="M4 8h8" />}
      {priority === 1 && (
        <g>
          <rect className="fill" x="2" y="2" width="12" height="12" rx="3" />
          <path className="cut" d="M8 4.8v4M8 11v.2" />
        </g>
      )}
      {lit !== undefined &&
        [0, 1, 2].map((b) => <rect key={b} className={b < lit ? 'fill' : 'fill unlit'} x={2.5 + b * 4} y={10 - b * 3} width="3" height={4 + b * 3} rx="1" />)}
    </svg>
  )
}

const ICONS = {
  inbox: 'M3.5 13.5 6 5.4A1.5 1.5 0 0 1 7.4 4.5h9.2a1.5 1.5 0 0 1 1.4.9l2.5 8.1V18a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 3.5 18v-4.5Zm0 0h4.5l1 2h6l1-2h4.5',
  cycle: 'M19 12a7 7 0 0 1-12.3 4.6M5 12a7 7 0 0 1 12.3-4.6M17.5 3.5v4h-4M6.5 20.5v-4h4',
  today: 'M12 8.5a3.5 3.5 0 1 1 0 7 3.5 3.5 0 0 1 0-7ZM12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6 7 7M17 17l1.4 1.4M5.6 18.4 7 17M17 7l1.4-1.4',
  all: 'M9 6.5h11M9 12h11M9 17.5h11M4.5 6.5h.01M4.5 12h.01M4.5 17.5h.01',
  plus: 'M12 5v14M5 12h14',
  close: 'm6 6 12 12M18 6 6 18',
  search: 'M10.5 4a6.5 6.5 0 1 1 0 13 6.5 6.5 0 0 1 0-13ZM15.5 15.5 20 20',
  chevron: 'm9 6 6 6-6 6',
  check: 'm5 12.5 4.5 4.5L19 7.5',
  reopen: 'M9 14 4 9l5-5M4 9h10.5a5.5 5.5 0 0 1 0 11H11',
  subissue: 'M6 4v8a3 3 0 0 0 3 3h9m-3-3 3 3-3 3',
  signout: 'M14 4h4a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-4M10 16l-4-4 4-4M6 12h10',
}
export type IconName = keyof typeof ICONS

export const Icon = ({ name, className = '' }: { name: IconName; className?: string }) => (
  <svg className={`icon ${className}`} viewBox="0 0 24 24" aria-hidden="true">
    <path d={ICONS[name]} />
  </svg>
)

/** A label's or project's own color, as a small dot. */
export const Dot = ({ color }: { color: string }) => <span className="dot" style={{ background: color }} aria-hidden="true" />
