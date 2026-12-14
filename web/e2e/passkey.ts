// A test passkey for the browser checks. The server side gets the public half in an enrolled-passkey file, in the
// format Grimoire's web view writes; the browser gets the private half in Chromium's fake authenticator. Made fresh
// for each run, kept in the throwaway test folder, never committed.

import { generateKeyPairSync, randomBytes } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import type { Page } from '@playwright/test'

export const PORT = 18799
export const ORIGIN = `http://localhost:${PORT}`
/** Where serve.ts leaves the browser's half for the spec (a fixed name: the two run in different processes). */
export const KEY_FILE = join(tmpdir(), `ledger-web-e2e-passkey-${PORT}.json`)

type BrowserHalf = { id: string; privateKey: string; userHandle: string }

/** COSE (RFC 9053) encoding of a P-256 public key, as WebAuthn and the enrolled-passkey file hold it. */
function cose(x: Buffer, y: Buffer): Buffer {
  return Buffer.concat([Buffer.from([0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20]), x, Buffer.from([0x22, 0x58, 0x20]), y])
}

/** Makes a passkey, writes the enrolled file at `enrolledFile` and the browser's half at KEY_FILE. */
export function makeTestPasskey(enrolledFile: string): void {
  const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' })
  const jwk = publicKey.export({ format: 'jwk' })
  const id = randomBytes(16).toString('base64url')
  const enrolled = [
    {
      id,
      publicKey: cose(Buffer.from(jwk.x!, 'base64url'), Buffer.from(jwk.y!, 'base64url')).toString('base64url'),
      counter: 0,
      name: 'test device',
      createdAt: Date.now(),
    },
  ]
  writeFileSync(enrolledFile, JSON.stringify(enrolled), { mode: 0o600 })
  const half: BrowserHalf = {
    id,
    privateKey: privateKey.export({ format: 'der', type: 'pkcs8' }).toString('base64'),
    userHandle: Buffer.from('owner').toString('base64'),
  }
  writeFileSync(KEY_FILE, JSON.stringify(half), { mode: 0o600 })
}

/** Chromium's built-in fake authenticator, holding the test passkey: a device that says yes to every prompt. */
export async function addTestPasskey(page: Page, withCredential = true): Promise<void> {
  const cdp = await page.context().newCDPSession(page)
  await cdp.send('WebAuthn.enable')
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: {
      protocol: 'ctap2',
      transport: 'internal',
      hasResidentKey: true,
      hasUserVerification: true,
      isUserVerified: true,
      automaticPresenceSimulation: true,
    },
  })
  if (!withCredential) return
  const half = JSON.parse(readFileSync(KEY_FILE, 'utf8')) as BrowserHalf
  await cdp.send('WebAuthn.addCredential', {
    authenticatorId,
    credential: {
      credentialId: Buffer.from(half.id, 'base64url').toString('base64'),
      isResidentCredential: true,
      rpId: 'localhost',
      privateKey: half.privateKey,
      userHandle: half.userHandle,
      signCount: 0,
    },
  })
}
