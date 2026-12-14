// A description's Markdown, read-only and simple: paragraphs, headings, list items, bold, italic, code and links.
// Built as React elements (never as HTML), so nothing in a description can run.

import type { ReactNode } from 'react'

const INLINE = /(`[^`]+`)|(\*\*[^*]+\*\*)|(__[^_]+__)|(\*[^*\s][^*]*\*)|(_[^_\s][^_]*_)|(\[[^\]]+\]\([^)\s]+\))/g
const SAFE_LINK = /^(https?:|mailto:)/i

export function inline(text: string): ReactNode[] {
  const out: ReactNode[] = []
  let last = 0
  for (const m of text.matchAll(INLINE)) {
    const at = m.index ?? 0
    if (at > last) out.push(text.slice(last, at))
    const s = m[0]
    const key = `${at}`
    if (m[1]) out.push(<code key={key}>{s.slice(1, -1)}</code>)
    else if (m[2] || m[3]) out.push(<strong key={key}>{inline(s.slice(2, -2))}</strong>)
    else if (m[4] || m[5]) out.push(<em key={key}>{inline(s.slice(1, -1))}</em>)
    else {
      const [, label = '', href = ''] = s.match(/^\[([^\]]+)\]\(([^)\s]+)\)$/) ?? []
      out.push(
        SAFE_LINK.test(href) ? (
          <a key={key} href={href} target="_blank" rel="noopener noreferrer">
            {inline(label)}
          </a>
        ) : (
          s
        ),
      )
    }
    last = at + s.length
  }
  if (last < text.length) out.push(text.slice(last))
  return out
}

export function Markdown({ text }: { text: string }) {
  const blocks = text.replace(/\r\n/g, '\n').split(/\n{2,}/)
  return (
    <div className="markdown">
      {blocks.map((block, b) => {
        const lines = block.split('\n')
        if (lines.every((l) => /^\s*[-*] /.test(l)))
          return (
            <ul key={b}>
              {lines.map((l, i) => {
                const item = l.replace(/^\s*[-*] /, '')
                const task = item.match(/^\[( |x)\] (.*)$/i)
                return <li key={i}>{task ? [`${task[1] === ' ' ? '☐' : '☑'} `, ...inline(task[2] ?? '')] : inline(item)}</li>
              })}
            </ul>
          )
        const heading = block.match(/^(#{1,6}) (.*)$/)
        if (heading && lines.length === 1) return <h4 key={b}>{inline(heading[2] ?? '')}</h4>
        return <p key={b}>{lines.flatMap((l, i) => (i === 0 ? inline(l) : [<br key={`br${i}`} />, ...inline(l)]))}</p>
      })}
    </div>
  )
}
