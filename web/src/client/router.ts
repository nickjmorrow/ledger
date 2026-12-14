// A tiny history router. Lists: "/" the current cycle, "/inbox", "/today", "/all", "/project/<name>", "/label/<name>",
// "/search?q=". "/issue/<MOR-n>" opens an issue's panel over the list that was last on screen (the current cycle
// after a reload).

import { useSyncExternalStore } from 'react'

export type ListRoute =
  | { name: 'cycle' }
  | { name: 'inbox' }
  | { name: 'today' }
  | { name: 'all' }
  | { name: 'project'; project: string }
  | { name: 'label'; label: string }
  | { name: 'search'; query: string }

export type Route = { list: ListRoute; listPath: string; issue: string | null }

const decode = (s: string): string | null => {
  try {
    const v = decodeURIComponent(s)
    return v.trim() === '' ? null : v
  } catch {
    return null
  }
}

export function parseList(pathname: string, search: string): ListRoute | null {
  if (pathname === '/') return { name: 'cycle' }
  if (pathname === '/inbox') return { name: 'inbox' }
  if (pathname === '/today') return { name: 'today' }
  if (pathname === '/all') return { name: 'all' }
  if (pathname === '/search') return { name: 'search', query: new URLSearchParams(search).get('q') ?? '' }
  if (pathname.startsWith('/project/')) {
    const project = decode(pathname.slice('/project/'.length))
    if (project) return { name: 'project', project }
  }
  if (pathname.startsWith('/label/')) {
    const label = decode(pathname.slice('/label/'.length))
    if (label) return { name: 'label', label }
  }
  return null
}

export const listPath = (r: ListRoute): string => {
  switch (r.name) {
    case 'cycle':
      return '/'
    case 'project':
      return `/project/${encodeURIComponent(r.project)}`
    case 'label':
      return `/label/${encodeURIComponent(r.label)}`
    case 'search':
      return `/search?q=${encodeURIComponent(r.query)}`
    default:
      return `/${r.name}`
  }
}
export const issuePath = (ref: string) => `/issue/${encodeURIComponent(ref)}`

// The list under an open issue: the last list shown, kept in memory only.
let lastList = '/'

function parse(href: string): Route {
  const [pathname = '/', query = ''] = href.split('?')
  const search = query ? `?${query}` : ''
  if (pathname.startsWith('/issue/')) {
    const issue = decode(pathname.slice('/issue/'.length))
    if (issue) {
      const [p = '/', q = ''] = lastList.split('?')
      return { list: parseList(p, q ? `?${q}` : '') ?? { name: 'cycle' }, listPath: lastList, issue }
    }
  }
  const list = parseList(pathname, search) ?? { name: 'cycle' }
  lastList = listPath(list)
  return { list, listPath: lastList, issue: null }
}

const listeners = new Set<() => void>()
const subscribe = (fn: () => void) => {
  listeners.add(fn)
  window.addEventListener('popstate', fn)
  return () => {
    listeners.delete(fn)
    window.removeEventListener('popstate', fn)
  }
}

export function navigate(path: string, opts: { replace?: boolean } = {}): void {
  if (path === location.pathname + location.search) return
  if (opts.replace) history.replaceState(null, '', path)
  else history.pushState(null, '', path)
  for (const fn of listeners) fn()
}

let cachedHref = ''
let cachedRoute: Route = { list: { name: 'cycle' }, listPath: '/', issue: null }
const snapshot = (): Route => {
  const href = location.pathname + location.search
  if (href !== cachedHref) {
    cachedHref = href
    cachedRoute = parse(href)
  }
  return cachedRoute
}

export function useRoute(): Route {
  return useSyncExternalStore(subscribe, snapshot)
}

/** For links: a plain click navigates in the page; a modified click is left to the browser (a new tab). */
export const go = (path: string) => (e: { metaKey: boolean; ctrlKey: boolean; shiftKey: boolean; button: number; preventDefault(): void }) => {
  if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return
  e.preventDefault()
  navigate(path)
}
