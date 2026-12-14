import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { Passkeys, SESSION_IDLE_MS, SESSION_MAX_MS, Sessions } from './auth.ts'

describe('Sessions', () => {
  it('end after 30 idle minutes, after 8 hours however busy, and on sign-out', () => {
    let now = 0
    const s = new Sessions(() => now)
    const a = s.create('key')
    now += SESSION_IDLE_MS - 1
    expect(s.check(a)).toBe(true)
    now += SESSION_IDLE_MS + 1
    expect(s.check(a)).toBe(false)

    now = 0
    const b = s.create('key')
    for (now = 0; now < SESSION_MAX_MS; now += SESSION_IDLE_MS / 2) expect(s.check(b)).toBe(true)
    now = SESSION_MAX_MS + 1
    expect(s.check(b)).toBe(false)

    const c = s.create('key')
    s.end(c)
    expect(s.check(c)).toBe(false)
    expect(s.check(undefined)).toBe(false)
    expect(s.check('made-up')).toBe(false)
  })

  it('end when the passkey that opened them is no longer enrolled', () => {
    const enrolled = new Set(['key-a', 'key-b'])
    const s = new Sessions(Date.now, (k) => enrolled.has(k))
    const a = s.create('key-a')
    const b = s.create('key-b')
    enrolled.delete('key-a')
    expect(s.check(a)).toBe(false)
    expect(s.check(b)).toBe(true)
  })
})

describe('Passkeys', () => {
  let dir: string
  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), 'ledger-web-auth-'))
  })
  afterEach(() => rmSync(dir, { recursive: true, force: true }))
  const keys = (enrolled = join(dir, 'passkeys.json')) =>
    new Passkeys({ rpId: 'localhost', origin: 'http://localhost:1', enrolled, counters: join(dir, 'data/counters.json') })
  const answer = (id: string) => ({ id, rawId: id, type: 'public-key', response: {}, clientExtensionResults: {} }) as never

  it('rejects a passkey that is not enrolled, and fails closed with no enrolled file or a broken one', async () => {
    writeFileSync(join(dir, 'passkeys.json'), JSON.stringify([{ id: 'known', publicKey: 'AA', counter: 0 }]))
    expect(await keys().login(answer('unknown'))).toBe('rejected')
    expect(await keys().login(answer('known'))).toBe('rejected')
    expect(await keys(join(dir, 'missing.json')).login(answer('known'))).toBe('rejected')
    writeFileSync(join(dir, 'broken.json'), '{not json')
    expect(await keys(join(dir, 'broken.json')).login(answer('known'))).toBe('rejected')
  })

  it('counts only answers from an enrolled passkey to a live challenge toward 10 a minute', async () => {
    writeFileSync(join(dir, 'passkeys.json'), JSON.stringify([{ id: 'known', publicKey: 'AA', counter: 0 }]))
    const k = keys()
    // Junk from someone without the passkey never locks the owner out.
    for (let i = 0; i < 30; i++) expect(await k.login(answer('unknown'))).toBe('rejected')
    for (let i = 0; i < 30; i++) expect(await k.login(answer('known'))).toBe('rejected')
    // Each counted answer uses up its challenge, so each attempt asks for a new one, as a browser would.
    const signed = async () => {
      const { challenge } = await k.loginOptions()
      const clientDataJSON = Buffer.from(JSON.stringify({ type: 'webauthn.get', challenge })).toString('base64url')
      return { id: 'known', rawId: 'known', type: 'public-key', response: { clientDataJSON }, clientExtensionResults: {} } as never
    }
    for (let i = 0; i < 10; i++) expect(await k.login(await signed())).toBe('rejected')
    expect(await k.login(await signed())).toBe('too-many')
  })

  it('offers sign-in for the configured host, needing the user to be verified', async () => {
    const o = await keys().loginOptions()
    expect(o.rpId).toBe('localhost')
    expect(o.userVerification).toBe('required')
    expect(o.challenge.length).toBeGreaterThan(20)
  })
})
