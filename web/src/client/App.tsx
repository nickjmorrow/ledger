import { startAuthentication } from '@simplewebauthn/browser'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import type { Status } from '../shared/types.ts'
import { api, setOnSignedOut } from './api.ts'
import { SaveBadge, SEARCH_ID, Sidebar } from './Chrome.tsx'
import { Composer, type Draft } from './Composer.tsx'
import { IssuePanel } from './IssuePanel.tsx'
import { ListScreen } from './Lists.tsx'
import { COLLAPSED_BY_DEFAULT, useBoard } from './model.ts'
import { clearComposer, peekComposer } from './rescue.ts'
import { type ListRoute, navigate, useRoute } from './router.ts'
import { WritesProvider } from './writes.tsx'

function SignIn({ onDone }: { onDone(): void }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const signIn = async () => {
    setBusy(true)
    setError(null)
    try {
      const response = await startAuthentication({ optionsJSON: await api.loginOptions() })
      await api.loginVerify(response)
      onDone()
    } catch (err) {
      const e = err as Error
      setError(e.name === 'NotAllowedError' ? 'No passkey was used. Try again, or use a device that has your passkey.' : e.message)
    } finally {
      setBusy(false)
    }
  }
  return (
    <main className="sign-in">
      <div className="role-label overline">Personal tracker</div>
      <h1>Ledger</h1>
      <button type="button" className="button-primary compact" disabled={busy} onClick={() => void signIn()}>
        {busy ? 'Waiting for your passkey…' : 'Sign in with a passkey'}
      </button>
      {error && (
        <div className="notice warning" role="alert">
          <span className="sym">!</span>
          <div>
            <b>Couldn't sign in</b>
            <span>{error}</span>
          </div>
        </div>
      )}
    </main>
  )
}

const typing = (el: Element | null) =>
  el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement || el instanceof HTMLSelectElement || (el as HTMLElement | null)?.isContentEditable

function draftFor(list: ListRoute, status?: Status): Draft {
  return {
    status: status ?? (list.name === 'today' ? 'today' : list.name === 'inbox' ? 'inbox' : 'todo'),
    project: list.name === 'project' ? list.project : null,
    labels: list.name === 'label' ? [list.label] : [],
  }
}

function Shell({ onSignOut }: { onSignOut(): Promise<void> }) {
  const route = useRoute()
  const board = useBoard()
  const [collapsed, setCollapsed] = useState(() => new Set<Status>(COLLAPSED_BY_DEFAULT))
  // A new issue the session ended under opens again, with what was typed.
  const [composing, setComposing] = useState<Draft | null>(() => {
    const text = peekComposer()
    return text ? { status: 'todo', project: null, labels: [], text } : null
  })
  useEffect(() => clearComposer(), [])
  const [signOutError, setSignOutError] = useState<string | null>(null)
  const signOut = () => {
    setSignOutError(null)
    onSignOut().catch((err: Error) => setSignOutError(err.message))
  }
  const closePanel = () => navigate(route.listPath)
  const keys = useRef({ route, composing, closePanel })
  keys.current = { route, composing, closePanel }

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const { route, composing, closePanel } = keys.current
      if (e.key === 'Escape') {
        if (composing) return setComposing(null)
        if (typing(document.activeElement)) return (document.activeElement as HTMLElement).blur()
        if (route.issue) closePanel()
        return
      }
      if (e.metaKey || e.ctrlKey || e.altKey || composing || typing(document.activeElement)) return
      if (e.key === 'c') {
        e.preventDefault()
        setComposing(draftFor(route.list))
      } else if (e.key === '/') {
        e.preventDefault()
        document.getElementById(SEARCH_ID)?.focus()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  const toggle = (s: Status) =>
    setCollapsed((c) => {
      const next = new Set(c)
      if (!next.delete(s)) next.add(s)
      return next
    })

  return (
    <WritesProvider>
      <div className={`shell${route.issue ? ' with-panel' : ''}`}>
        <Sidebar board={board.data} list={route.list} onSignOut={signOut} />
        <main className="content">
          {board.data ? (
            <ListScreen
              board={board.data}
              list={route.list}
              openIssue={route.issue}
              collapsed={collapsed}
              onToggle={toggle}
              onNew={(status) => setComposing(draftFor(route.list, status))}
            />
          ) : board.error ? (
            <div className="notice warning" role="alert">
              <span className="sym">!</span>
              <div>
                <b>Couldn't load your issues</b>
                <span>{board.error.message}</span>
              </div>
              <button type="button" className="link" onClick={() => void board.refetch()}>
                Try again
              </button>
            </div>
          ) : null}
        </main>
        {route.issue && board.data && <IssuePanel board={board.data} issueRef={route.issue} onClose={closePanel} />}
        <SaveBadge />
        {signOutError && (
          <div className="save-badge notice warning" role="alert">
            <span className="sym">!</span>
            <div>
              <b>Couldn't sign out</b>
              <span>The server said: {signOutError}. You're still signed in; try again in a moment.</span>
            </div>
            <button type="button" className="link" onClick={() => setSignOutError(null)}>
              Dismiss
            </button>
          </div>
        )}
        {composing && board.data && <Composer board={board.data} initial={composing} onClose={() => setComposing(null)} />}
      </div>
    </WritesProvider>
  )
}

export function App() {
  const client = useQueryClient()
  const session = useQuery({ queryKey: ['session'], queryFn: api.session })
  // Signing out, or the server ending the session, drops every issue held in memory.
  const forget = () => {
    client.removeQueries({ predicate: (q) => q.queryKey[0] !== 'session' })
    client.setQueryData(['session'], { signedIn: false })
  }
  useEffect(() => setOnSignedOut(forget))
  if (session.isPending) return null
  if (session.error) return <p className="notice warning">Can't reach the server: {session.error.message}</p>
  if (!session.data.signedIn) return <SignIn onDone={() => client.setQueryData(['session'], { signedIn: true })} />
  // Sign-in shows only once the server has ended the session; a failure leaves the page as it is, with a notice.
  return <Shell onSignOut={() => api.logout().then(forget)} />
}
