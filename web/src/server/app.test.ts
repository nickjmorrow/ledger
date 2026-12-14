import type { Hono } from 'hono'
import type { Board, Issue } from '../shared/types.ts'
import { createApp } from './app.ts'
import { Passkeys, Sessions } from './auth.ts'
import { LedgerError } from './ledger.ts'
import { makeTestLedger } from './testLedger.ts'
import { Tracker } from './tracker.ts'

const ORIGIN = 'https://tasks.test'
let app: Hono
let cookie: string
let cleanup: () => void

beforeAll(async () => {
  const t = await makeTestLedger()
  cleanup = t.cleanup
  const sessions = new Sessions()
  cookie = `ledger_session=${sessions.create('test-passkey')}`
  const passkeys = new Passkeys({ rpId: 'tasks.test', origin: ORIGIN, enrolled: `${t.dir}/none.json`, counters: `${t.dir}/counters.json` })
  app = createApp({ tracker: new Tracker(t.ledger), passkeys, sessions, origin: ORIGIN })
})
afterAll(() => cleanup())

const get = (path: string, signedIn = true) => app.request(path, { headers: signedIn ? { Cookie: cookie } : {} })
const send = (method: string, path: string, body: unknown, headers: Record<string, string> = {}) =>
  app.request(path, {
    method,
    body: JSON.stringify(body),
    headers: { Cookie: cookie, Origin: ORIGIN, 'X-Ledger': '1', 'Content-Type': 'application/json', ...headers },
  })

describe('signed out', () => {
  it('gives nothing but the sign-in routes', async () => {
    expect((await get('/api/board', false)).status).toBe(401)
    expect((await get('/api/search?q=ferns', false)).status).toBe(401)
    expect(await (await get('/api/auth/session', false)).json()).toEqual({ signedIn: false })
    const res = await app.request('/api/issues', { method: 'POST', body: '{"title":"x"}', headers: { Origin: ORIGIN, 'X-Ledger': '1' } })
    expect(res.status).toBe(401)
  })

  it('has no way to add a passkey', async () => {
    for (const path of ['/enroll/options', '/api/auth/register/options', '/api/passkeys']) expect((await send('POST', path, {})).status).toBe(404)
  })
})

describe('writes', () => {
  it('need our origin and the X-Ledger header, even signed in', async () => {
    expect((await send('POST', '/api/issues', { title: 'x' }, { Origin: 'https://evil.test' })).status).toBe(403)
    expect((await send('POST', '/api/issues', { title: 'x' }, { 'X-Ledger': '' })).status).toBe(403)
    expect((await send('POST', '/api/auth/login/options', {}, { Origin: 'https://evil.test' })).status).toBe(403)
  })

  it('check every field before it reaches the CLI', async () => {
    const bad: unknown[] = [
      { title: '' },
      { title: 'x', status: 'later' },
      { title: 'x', priority: 9 },
      { title: 'x', due: 'tomorrow' },
      { title: 'x', due: '2026-02-30' },
      { title: 'x', due: '2026-13-45' },
      { title: 'x', labels: 'Home' },
      { title: 'x', parent: '--db=/elsewhere' },
      { title: 'x', cycle: -1 },
      { title: 'x', author: 'someone' },
      { title: 'x'.repeat(501) },
      ['not', 'an', 'object'],
    ]
    for (const body of bad) expect((await send('POST', '/api/issues', body)).status, JSON.stringify(body)).toBe(400)
    expect((await send('PATCH', '/api/issues/--help', { title: 'x' })).status).toBe(400)
    expect((await send('PATCH', '/api/issues/MOR-1', {})).status).toBe(400)
  })

  it('refuse an unknown issue, label or project, or a parent loop, with the reason', async () => {
    const res = await send('PATCH', '/api/issues/MOR-999', { title: 'x' })
    expect(res.status).toBe(400)
    expect(((await res.json()) as { error: string }).error).toMatch(/no issue/)
    const loop = await send('PATCH', '/api/issues/MOR-3', { parent: 'MOR-4' })
    expect(loop.status).toBe(400)
    expect(((await loop.json()) as { error: string }).error).toMatch(/can't be its parent/)
  })

  it('keep a fault in ledger itself (not a refusal) to a plain 500', async () => {
    const failing = { search: async () => Promise.reject(new LedgerError('SQLite error 11: database disk image is malformed', 1, 'issue list')) }
    const sessions = new Sessions()
    const faulty = createApp({ tracker: failing as never, passkeys: {} as never, sessions, origin: ORIGIN })
    const res = await faulty.request('/api/search?q=x', { headers: { Cookie: `ledger_session=${sessions.create('k')}` } })
    expect(res.status).toBe(500)
    expect(await res.text()).not.toMatch(/SQLite/)
  })

  it('refuse a body over the limit, still with the security headers', async () => {
    const res = await send('POST', '/api/issues', { title: 'x', description: 'x'.repeat(2 * 1024 * 1024) })
    expect(res.status).toBe(413)
    expect(res.headers.get('Content-Security-Policy')).toContain("default-src 'self'")
  })

  it('treat text that looks like an option as text', async () => {
    const res = await send('POST', '/api/issues', { title: '--db=/tmp/elsewhere', description: '--help' })
    expect(res.status).toBe(200)
    const issue = (await res.json()) as Issue
    expect(issue.title).toBe('--db=/tmp/elsewhere')
    expect(issue.description).toBe('--help')
  })
})

describe('signed in', () => {
  it('reads the board: issues, labels, projects, cycles and the current cycle', async () => {
    const res = await get('/api/board')
    expect(res.status).toBe(200)
    expect(res.headers.get('Cache-Control')).toBe('no-store')
    expect(res.headers.get('Content-Security-Policy')).toContain("default-src 'self'")
    const board = (await res.json()) as Board
    expect(board.issues.find((i) => i.identifier === 'MOR-1')?.title).toBe('Water the ferns')
    expect(
      board.issues
        .filter((i) => i.parent === 'MOR-3')
        .map((i) => i.identifier)
        .sort(),
    ).toEqual(['MOR-4', 'MOR-5'])
    expect(board.labels.map((l) => l.name).sort()).toEqual(['Errands', 'Home', 'Work'])
    expect(board.projects.map((p) => p.name)).toEqual(['Garden'])
    expect(board.currentCycle).toBe(board.cycles.find((c) => c.number === board.currentCycle)?.number)
  })

  it('creates, edits, completes and searches, numbering at once as the hub', async () => {
    const created = (await (
      await send('POST', '/api/issues', { title: 'Oil the gate hinge', labels: ['Home'], project: 'Garden', parent: 'MOR-3' })
    ).json()) as Issue
    expect(created.identifier).toMatch(/^MOR-\d+$/)
    expect(created.parent).toBe('MOR-3')
    const edited = (await (
      await send('PATCH', `/api/issues/${created.id}`, { priority: 'high', due: '2030-02-01', labels: ['Home', 'Errands'], cycle: 'current' })
    ).json()) as Issue
    expect(edited.priority).toBe(2)
    expect(edited.dueDate).toBe('2030-02-01')
    expect(edited.labelNames.sort()).toEqual(['Errands', 'Home'])
    const done = (await (await send('PATCH', `/api/issues/${created.identifier}`, { status: 'done', due: null, project: null, parent: null })).json()) as Issue
    expect(done.status).toBe('done')
    expect(done.completedAt).toBeTruthy()
    expect(done.dueDate).toBeNull()
    expect(done.project).toBeNull()
    expect(done.parent).toBeNull()
    const hits = (await (await get('/api/search?q=hinge')).json()) as Issue[]
    expect(hits.map((i) => i.id)).toEqual([created.id])
    expect(await (await get('/api/search?q=')).json()).toEqual([])
  })
})
