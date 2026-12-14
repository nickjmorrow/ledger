// Every call to the server. A 401 means the session ended: the app is told so it can show sign-in.

import type { Board, Issue, IssueFields } from '../shared/types.ts'

export class ApiError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

let onSignedOut = () => {}
export function setOnSignedOut(fn: () => void): void {
  onSignedOut = fn
}

async function call<T>(method: string, path: string, body?: unknown): Promise<T> {
  const res = await fetch(path, {
    method,
    credentials: 'same-origin',
    cache: 'no-store',
    headers: method === 'GET' ? {} : { 'Content-Type': 'application/json', 'X-Ledger': '1' },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
  if (res.status === 401 && !path.startsWith('/api/auth/')) onSignedOut()
  const data = (await res.json().catch(() => ({}))) as { error?: string }
  if (!res.ok) throw new ApiError(res.status, data.error ?? `the server answered ${res.status}`)
  return data as T
}

export const api = {
  session: () => call<{ signedIn: boolean }>('GET', '/api/auth/session'),
  loginOptions: () => call<never>('POST', '/api/auth/login/options', {}),
  loginVerify: (response: unknown) => call<{ ok: true }>('POST', '/api/auth/login/verify', response),
  logout: () => call<{ ok: true }>('POST', '/api/auth/logout', {}),
  board: () => call<Board>('GET', '/api/board'),
  search: (q: string) => call<Issue[]>('GET', `/api/search?q=${encodeURIComponent(q)}`),
  create: (fields: IssueFields & { title: string }) => call<Issue>('POST', '/api/issues', fields),
  edit: (id: string, fields: IssueFields) => call<Issue>('PATCH', `/api/issues/${encodeURIComponent(id)}`, fields),
}
