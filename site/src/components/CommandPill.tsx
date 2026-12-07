import { useEffect, useRef, useState } from 'react'
import { GlassCard } from './liquid-glass/glass-card'

const DISPLAY = 'claude mcp add mecua -- ./bin/cua-mcp'
const FULL =
  'claude mcp add --transport stdio --scope user mecua -- "$HOME/agents-shared/codex-computer-use/bin/cua-mcp"'

export function CommandPill() {
  const [copied, setCopied] = useState(false)
  const timer = useRef<number | undefined>(undefined)

  useEffect(() => {
    return () => window.clearTimeout(timer.current)
  }, [])

  async function copy() {
    try {
      await navigator.clipboard.writeText(FULL)
    } catch {
      const textarea = document.createElement('textarea')
      textarea.value = FULL
      textarea.style.position = 'fixed'
      textarea.style.opacity = '0'
      document.body.appendChild(textarea)
      textarea.select()
      try {
        document.execCommand('copy')
      } catch {
        /* ignore */
      }
      document.body.removeChild(textarea)
    }

    setCopied(true)
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => setCopied(false), 1600)
  }

  return (
    <GlassCard className="command-glass rounded-full" tint={0.35} blur={12}>
      <div className="command-pill">
        <button
          type="button"
          className="copy-btn"
          onClick={copy}
          aria-label={copied ? 'Copied' : 'Copy install command'}
        >
          <span className={`copy-icon${copied ? ' is-check' : ''}`}>
            <svg
              className="icon-copy"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.75"
              strokeLinecap="round"
              strokeLinejoin="round"
              aria-hidden="true"
            >
              <path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1" />
              <rect x="9" y="9" width="13" height="13" rx="2" />
            </svg>
            <svg
              className="icon-check"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
              aria-hidden="true"
            >
              <path d="M4.5 12.5l4.4 4.4L19.5 6.8" />
            </svg>
          </span>
        </button>
        <code className="command-code">{DISPLAY}</code>
      </div>
    </GlassCard>
  )
}
