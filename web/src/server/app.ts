// The HTTP app, the one published to the internet: everything but the sign-in routes needs a session. There is no
// enrollment page: passkeys are added on the Grimoire web view's private-network page and only read here.

import { existsSync } from 'node:fs'
import { join } from 'node:path'
import { serveStatic } from '@hono/node-server/serve-static'
import { type Context, Hono } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { deleteCookie, getCookie, setCookie } from 'hono/cookie'
import { type Passkeys, SESSION_MAX_MS, type Sessions } from './auth.ts'
import { LedgerError } from './ledger.ts'
import { BadRequest, type Tracker } from './tracker.ts'

// Not Grimoire's cookie name: both sites share a host, and a browser keeps one cookie jar per host, whatever the port.
const COOKIE = 'ledger_session'
// The longest description (100,000 characters) as JSON, with room to spare; anything bigger is refused unread.
const MAX_BODY = 1024 * 1024

export type AppDeps = {
  tracker: Tracker
  passkeys: Passkeys
  sessions: Sessions
  /** The origin a write may come from: this site. */
  origin: string
  /** The built client; omitted in API tests. */
  clientDir?: string
}

const json = async (c: Context): Promise<Record<string, unknown>> => {
  const body = await c.req.json().catch(() => null)
  if (body === null || typeof body !== 'object' || Array.isArray(body)) throw new BadRequest('expected a JSON object')
  return body as Record<string, unknown>
}

export function createApp(deps: AppDeps): Hono {
  const { tracker, passkeys, sessions } = deps
  const app = new Hono()

  app.use('*', async (c, next) => {
    await next()
    c.header('Content-Security-Policy', "default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
    c.header('X-Content-Type-Options', 'nosniff')
    c.header('X-Frame-Options', 'DENY')
    c.header('Referrer-Policy', 'no-referrer')
    c.header('Cache-Control', 'no-store')
  })
  app.use('*', bodyLimit({ maxSize: MAX_BODY, onError: (c) => c.json({ error: 'that request is too large' }, 413) }))
  app.onError((err, c) => {
    if (err instanceof BadRequest) return c.json({ error: err.message }, 400)
    // ledger refuses a request it can't do (an unknown issue, label or project, a parent loop) with a reason for the
    // person. Any other failure (the database) is a fault: logged by subcommand, never passed on.
    if (err instanceof LedgerError && err.refused) return c.json({ error: err.message }, 400)
    // Never the message or stack: ledger's errors can quote issue text, and the log is not the place for it.
    console.error(err instanceof LedgerError ? `ledger ${err.subcommand} failed (exit ${err.code})` : `${c.req.method} ${c.req.routePath} failed: ${err.name}`)
    return c.json({ error: 'something went wrong on the server' }, 500)
  })

  // A write must come from our own page: right origin, plus a header a plain form can't send.
  app.use('/api/*', async (c, next) => {
    if (c.req.method === 'GET') return next()
    if (c.req.header('Origin') !== deps.origin || c.req.header('X-Ledger') !== '1') return c.json({ error: 'forbidden' }, 403)
    return next()
  })

  app.post('/api/auth/login/options', async (c) => c.json(await passkeys.loginOptions()))
  app.post('/api/auth/login/verify', async (c) => {
    const result = await passkeys.login((await json(c)) as never)
    if (result === 'too-many') return c.json({ error: 'too many sign-in attempts; wait a minute' }, 429)
    if (result === 'rejected') return c.json({ error: 'that passkey was not accepted' }, 401)
    sessions.end(getCookie(c, COOKIE))
    setCookie(c, COOKIE, sessions.create(result.passkey), { httpOnly: true, secure: true, sameSite: 'Strict', path: '/', maxAge: SESSION_MAX_MS / 1000 })
    return c.json({ ok: true })
  })
  app.post('/api/auth/logout', (c) => {
    sessions.end(getCookie(c, COOKIE))
    deleteCookie(c, COOKIE, { path: '/', secure: true })
    return c.json({ ok: true })
  })
  app.get('/api/auth/session', (c) => c.json({ signedIn: sessions.check(getCookie(c, COOKIE)) }))

  app.use('/api/*', async (c, next) => {
    if (c.req.path.startsWith('/api/auth/')) return next()
    if (!sessions.check(getCookie(c, COOKIE))) return c.json({ error: 'sign in first' }, 401)
    return next()
  })

  app.get('/api/board', async (c) => c.json(await tracker.board()))
  app.get('/api/search', async (c) => c.json(await tracker.search(c.req.query('q'))))
  app.post('/api/issues', async (c) => c.json(await tracker.create(await json(c))))
  app.patch('/api/issues/:id', async (c) => c.json(await tracker.edit(c.req.param('id'), await json(c))))

  app.all('/api/*', (c) => c.json({ error: 'not found' }, 404))
  if (deps.clientDir && existsSync(deps.clientDir)) {
    const dir = deps.clientDir
    app.get('*', serveStatic({ root: dir, rewriteRequestPath: (p) => (p === '/' ? '/index.html' : p) }))
    app.get('*', serveStatic({ path: join(dir, 'index.html') }))
  }
  return app
}
