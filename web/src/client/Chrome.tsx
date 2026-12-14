// What sits around the lists: the sidebar (search, the fixed views, projects and labels) and the save indicator.

import { useEffect, useState } from 'react'
import type { Board } from '../shared/types.ts'
import { Dot, Icon, type IconName } from './glyphs.tsx'
import { go, type ListRoute, listPath, navigate } from './router.ts'
import { useWrites } from './writes.tsx'

export const SEARCH_ID = 'search'

export function Sidebar({ board, list, onSignOut }: { board: Board | undefined; list: ListRoute; onSignOut(): void }) {
  const [search, setSearch] = useState(list.name === 'search' ? list.query : '')
  useEffect(() => {
    if (list.name === 'search') setSearch(list.query)
  }, [list])
  const current = listPath(list)
  const count = (s: string) => board?.issues.filter((i) => i.status === s).length ?? 0
  const link = (to: ListRoute, label: string, icon: IconName | { color: string }, n = 0) => {
    const path = listPath(to)
    return (
      <a key={path} href={path} className={path === current ? 'current' : ''} aria-current={path === current ? 'page' : undefined} onClick={go(path)}>
        {typeof icon === 'string' ? <Icon name={icon} /> : <Dot color={icon.color} />}
        <span className="name">{label}</span>
        {n > 0 && <span className="count role-figure-small">{n}</span>}
      </a>
    )
  }
  return (
    <aside className="sidebar">
      <div className="brand">Ledger</div>
      <form
        role="search"
        className="search field"
        onSubmit={(e) => {
          e.preventDefault()
          if (search.trim() !== '') navigate(listPath({ name: 'search', query: search.trim() }))
        }}
      >
        <Icon name="search" />
        <input
          id={SEARCH_ID}
          type="search"
          aria-label="Search issues"
          placeholder="Search"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Escape') {
              setSearch('')
              e.currentTarget.blur()
            }
          }}
        />
        <kbd>/</kbd>
      </form>
      <nav aria-label="Views">
        {link({ name: 'inbox' }, 'Inbox', 'inbox', count('inbox'))}
        {link({ name: 'cycle' }, 'Current Cycle', 'cycle')}
        {link({ name: 'today' }, 'Today', 'today', count('today'))}
        {link({ name: 'all' }, 'All Issues', 'all')}
      </nav>
      {board && board.projects.length > 0 && (
        <nav aria-label="Projects">
          <h3 className="section-label role-label">Projects</h3>
          {board.projects.map((p) => link({ name: 'project', project: p.name }, p.name, { color: p.color }))}
        </nav>
      )}
      {board && board.labels.length > 0 && (
        <nav aria-label="Labels">
          <h3 className="section-label role-label">Labels</h3>
          {board.labels.map((l) => link({ name: 'label', label: l.name }, l.name, { color: l.color }))}
        </nav>
      )}
      <button type="button" className="link sign-out" onClick={onSignOut}>
        <Icon name="signout" />
        Sign out
      </button>
    </aside>
  )
}

export function SaveBadge() {
  const { pending, error, clearError } = useWrites()
  if (error)
    return (
      <div className="save-badge notice warning" role="alert">
        <span className="sym">!</span>
        <div>
          <b>That change didn't save</b>
          <span>The server said: {error}. The list now shows what is saved.</span>
        </div>
        <button type="button" className="link" onClick={clearError}>
          Dismiss
        </button>
      </div>
    )
  return pending > 0 ? (
    <span className="save-badge status-toast" role="status">
      Saving…
    </span>
  ) : null
}
