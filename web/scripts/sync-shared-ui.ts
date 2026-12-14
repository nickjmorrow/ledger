// Copies SharedUI's web tokens into the web view, as Grimoire's web view does.
// Usage (from web/): node scripts/sync-shared-ui.ts <shared-ui checkout or archive> [version]
// The version is read with `git describe` when the folder is a checkout; give it as the second argument for an archive
// (`git -C <shared-ui> archive 0.12.0 docs/reference | tar -x -C <dir>`), which has no .git.
// Writes src/client/shared-ui/tokens.css (spacing, radii, motion, overlays, text roles and components, unchanged),
// src/client/shared-ui/ledger.css (the Ledger theme's faces and colors; Ledger is dark only)
// and src/client/shared-ui/VERSION. Ledger's faces are system ones (serif titles, monospaced figures), so there are no
// font files to copy.

import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const [checkout, given] = process.argv.slice(2)
if (!checkout) {
  console.error('Usage: node scripts/sync-shared-ui.ts <shared-ui checkout or archive> [version]')
  process.exit(2)
}
const reference = join(checkout, 'docs/reference')
const version =
  given ??
  (existsSync(join(checkout, '.git'))
    ? execFileSync('git', ['-C', checkout, 'describe', '--tags', '--always', '--dirty'], { encoding: 'utf8' }).trim()
    : undefined)
if (!version) {
  console.error(`${checkout} is not a git checkout: give the version as the second argument`)
  process.exit(2)
}
const dest = join(import.meta.dirname, '../src/client/shared-ui')

const html = readFileSync(join(reference, 'ledger.html'), 'utf8')
const block = (selector: string): string => {
  const start = html.indexOf(`\n${selector} {`)
  if (start < 0) throw new Error(`no "${selector}" block in ledger.html`)
  const end = html.indexOf('\n}', start)
  return html.slice(start + selector.length + 3, end).trim()
}
// The theme's faces are the second :root block (the first is the shared tokens, which tokens.css already has).
const facesAt = html.indexOf(':root {', html.indexOf('/* Components'))
if (facesAt < 0) throw new Error('no theme :root block in ledger.html')
const faces = html.slice(facesAt + 7, html.indexOf('\n}', facesAt)).trim()
if (/@font-face/.test(html)) throw new Error('ledger.html now has font files: copy them as Grimoire’s sync script does')
const indent = (s: string, pad: string) =>
  s
    .split('\n')
    .map((l) => pad + l.trim())
    .join('\n')

const header = `/* SharedUI ${version}, Ledger theme. Copied by scripts/sync-shared-ui.ts from docs/reference/ledger.html; do not edit. */`
const theme = `${header}
:root {
${indent(faces, '  ')}
  color-scheme: dark;
${indent(block('.scheme-dark'), '  ')}
}
`

mkdirSync(dest, { recursive: true })
writeFileSync(join(dest, 'tokens.css'), readFileSync(join(reference, 'tokens.css'), 'utf8'))
writeFileSync(join(dest, 'ledger.css'), theme)
writeFileSync(join(dest, 'VERSION'), `shared-ui: ${version}\n`)
console.log(`Synced SharedUI ${version} web tokens into ${dest}`)
