// Passkeys and sessions. One owner. The passkeys are the ones already enrolled for the Grimoire web view on the same
// host: a passkey belongs to a host name, not a port, so a site on that host can check a signature with the public
// key Grimoire's server stored. Ledger only reads that file and never adds, changes or removes a passkey; it keeps
// its own record of each passkey's signature counter. Sessions live in memory, so a restart signs everyone out.

import { randomBytes } from 'node:crypto'
import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { dirname } from 'node:path'
import { type AuthenticationResponseJSON, generateAuthenticationOptions, verifyAuthenticationResponse } from '@simplewebauthn/server'

export const SESSION_MAX_MS = 8 * 60 * 60_000
export const SESSION_IDLE_MS = 30 * 60_000
const CHALLENGE_MS = 5 * 60_000
const LOGIN_TRIES_PER_MINUTE = 10
/**
 * Challenges waiting for an answer, at most; asking for more drops the oldest. Generous, so that someone asking for
 * challenges over and over has to keep it up quickly to push out the owner's.
 */
const MAX_PENDING_CHALLENGES = 2000
/** Live sessions, at most; signing in past it ends the oldest. One owner needs a handful. */
const MAX_SESSIONS = 50

/** One entry of the enrolled-passkey file, as Grimoire's web server writes it. */
type Enrolled = { id: string; publicKey: string; counter: number; transports?: string[] }

export class Sessions {
  private live = new Map<string, { started: number; seen: number; passkey: string }>()
  private now: () => number
  private enrolled: (passkey: string) => boolean
  /** `enrolled` says whether a passkey is still enrolled; a session ends once the passkey that opened it is removed. */
  constructor(now: () => number = Date.now, enrolled: (passkey: string) => boolean = () => true) {
    this.now = now
    this.enrolled = enrolled
  }

  create(passkey: string): string {
    while (this.live.size >= MAX_SESSIONS) this.live.delete(this.live.keys().next().value!)
    const id = randomBytes(32).toString('base64url')
    this.live.set(id, { started: this.now(), seen: this.now(), passkey })
    return id
  }

  /** True while the session is inside both limits and its passkey is enrolled; a valid check counts as activity. */
  check(id: string | undefined): boolean {
    const s = id === undefined ? undefined : this.live.get(id)
    if (!s) return false
    const now = this.now()
    if (now - s.started > SESSION_MAX_MS || now - s.seen > SESSION_IDLE_MS || !this.enrolled(s.passkey)) {
      this.live.delete(id!)
      return false
    }
    s.seen = now
    return true
  }

  end(id: string | undefined): void {
    if (id !== undefined) this.live.delete(id)
  }
}

/** Challenges handed out and not yet used; each is good once, for a few minutes. */
class Challenges {
  private pending = new Map<string, number>()
  add(challenge: string): void {
    const now = Date.now()
    for (const [c, at] of this.pending) if (now - at > CHALLENGE_MS) this.pending.delete(c)
    while (this.pending.size >= MAX_PENDING_CHALLENGES) this.pending.delete(this.pending.keys().next().value!)
    this.pending.set(challenge, now)
  }
  has(challenge: string): boolean {
    const at = this.pending.get(challenge)
    return at !== undefined && Date.now() - at <= CHALLENGE_MS
  }
  take = (challenge: string): boolean => {
    const at = this.pending.get(challenge)
    this.pending.delete(challenge)
    return at !== undefined && Date.now() - at <= CHALLENGE_MS
  }
}

/**
 * `rpId`: the host name the passkeys were enrolled for. `origin`: this site, the only place sign-in may happen.
 * `enrolled`: the enrolled-passkey file (read only). `counters`: this site's own counter record.
 */
export type AuthConfig = { rpId: string; origin: string; enrolled: string; counters: string }

/** The passkey's id on a valid sign-in. */
export type LoginResult = { passkey: string } | 'rejected' | 'too-many'

export class Passkeys {
  private config: AuthConfig
  private challenges = new Challenges()
  private tries: number[] = []
  constructor(config: AuthConfig) {
    this.config = config
  }

  /** The enrolled passkeys; none when the file is missing or unreadable, so sign-in fails closed. */
  private enrolled(): Enrolled[] {
    try {
      const list: unknown = JSON.parse(readFileSync(this.config.enrolled, 'utf8'))
      if (!Array.isArray(list)) return []
      return list.filter((p): p is Enrolled => typeof p?.id === 'string' && typeof p.publicKey === 'string' && typeof p.counter === 'number')
    } catch {
      return []
    }
  }

  isEnrolled = (id: string): boolean => this.enrolled().some((p) => p.id === id)

  private counters(): Record<string, number> {
    if (!existsSync(this.config.counters)) return {}
    try {
      const value: unknown = JSON.parse(readFileSync(this.config.counters, 'utf8'))
      return value !== null && typeof value === 'object' && !Array.isArray(value) ? (value as Record<string, number>) : {}
    } catch {
      return {}
    }
  }

  private saveCounter(id: string, counter: number): void {
    const all = { ...this.counters(), [id]: counter }
    mkdirSync(dirname(this.config.counters), { recursive: true, mode: 0o700 })
    const tmp = `${this.config.counters}.tmp`
    writeFileSync(tmp, JSON.stringify(all, null, 2), { mode: 0o600 })
    chmodSync(tmp, 0o600)
    renameSync(tmp, this.config.counters)
  }

  async loginOptions() {
    const options = await generateAuthenticationOptions({ rpID: this.config.rpId, userVerification: 'required', allowCredentials: [] })
    this.challenges.add(options.challenge)
    return options
  }

  /**
   * The passkey for a valid sign-in by an enrolled passkey; 'too-many' past the per-minute limit. Only an answer from
   * an enrolled passkey to a live challenge counts toward the limit, so junk from someone without the passkey (who
   * can't know its id) can't lock the owner out. Never throws.
   */
  async login(response: AuthenticationResponseJSON): Promise<LoginResult> {
    try {
      const stored = this.enrolled().find((p) => p.id === response?.id)
      if (!stored || !this.challenges.has(challengeOf(response))) return 'rejected'
      const now = Date.now()
      this.tries = this.tries.filter((t) => now - t < 60_000)
      if (this.tries.length >= LOGIN_TRIES_PER_MINUTE) return 'too-many'
      this.tries.push(now)
      // The higher of Grimoire's count and ours: a passkey that counts its uses (most synced ones always say 0)
      // must never be accepted with a count either site has already seen.
      const ours = this.counters()[stored.id]
      const counter = Math.max(stored.counter, Number.isFinite(ours) ? ours! : 0)
      const result = await verifyAuthenticationResponse({
        response,
        expectedChallenge: this.challenges.take,
        expectedOrigin: this.config.origin,
        expectedRPID: this.config.rpId,
        credential: {
          id: stored.id,
          publicKey: new Uint8Array(Buffer.from(stored.publicKey, 'base64url')),
          counter,
          transports: stored.transports as never,
        },
        requireUserVerification: true,
      })
      if (!result.verified) return 'rejected'
      if (result.authenticationInfo.newCounter > counter) this.saveCounter(stored.id, result.authenticationInfo.newCounter)
      return { passkey: stored.id }
    } catch {
      return 'rejected'
    }
  }
}

/** The challenge a sign-in answers, from its client data; '' when there is none to read. */
function challengeOf(response: AuthenticationResponseJSON): string {
  try {
    const data: unknown = JSON.parse(Buffer.from(response.response.clientDataJSON, 'base64url').toString('utf8'))
    const challenge = (data as { challenge?: unknown })?.challenge
    return typeof challenge === 'string' ? challenge : ''
  } catch {
    return ''
  }
}
