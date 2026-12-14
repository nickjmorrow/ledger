// Text that was being saved when the session ended, held in memory only (never in storage) until the editor it came
// from is back after sign-in. Also the keep-alive that renews the session's idle timer while someone types.

import { api } from './api.ts'

export type ComposerText = { title: string; notes: string; status: string; priority: string; project: string; cycle: string; due: string; labels: string[] }
type Saved = { title?: string; description?: string }

const issues = new Map<string, Saved>()
let composer: ComposerText | null = null

export function rescueEdit(issueId: string, text: Saved): void {
  const saved = { ...issues.get(issueId) }
  if (text.title !== undefined) saved.title = text.title
  if (text.description !== undefined) saved.description = text.description
  issues.set(issueId, saved)
}
export const peekEdit = (issueId: string, field: keyof Saved): string | undefined => issues.get(issueId)?.[field]
export function clearEdit(issueId: string, field: keyof Saved): void {
  const saved = issues.get(issueId)
  if (!saved) return
  delete saved[field]
  if (saved.title === undefined && saved.description === undefined) issues.delete(issueId)
}

export const rescueComposer = (text: ComposerText) => {
  composer = text
}
export const peekComposer = () => composer
export const clearComposer = () => {
  composer = null
}

const KEEP_ALIVE_MS = 5 * 60_000
let lastKeepAlive = 0
/** Called on each keystroke in an editor: asks for the session at most once every five minutes, which renews it. */
export function keepAlive(): void {
  const now = Date.now()
  if (now - lastKeepAlive < KEEP_ALIVE_MS) return
  lastKeepAlive = now
  void api.session().catch(() => {})
}
