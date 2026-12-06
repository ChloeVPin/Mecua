import { CommandPill } from './components/CommandPill'
import { HeroVideo } from './components/HeroVideo'
import { LiveLogo } from './components/LiveLogo'
import { PrismEdge } from './components/PrismEdge'
import { useEntranceMotion } from './hooks/useEntranceMotion'

export default function App() {
  useEntranceMotion()

  return (
    <>
      <PrismEdge />
      <header className="hero" id="top">
        <div className="icon-band">
          <LiveLogo />
        </div>

        <div className="hero-headline-wrap">
          <h1 className="hero-headline">MECUA</h1>
        </div>

        <p className="hero-desc">
          A local MCP server that gives any coding agent Codex's computer use:
          a real mouse, a keyboard, and the screen itself. Nothing leaves your
          Mac.
        </p>
      </header>

      <main>
      <section className="stage-wrap" aria-label="Demo video">
        <div className="video-stage" id="video-stage">
          <HeroVideo />
        </div>
      </section>

      <section className="intro">
        MECUA doesn't pretend to be a new computer-use model. It wraps Codex
        Computer Use, the most efficient CUA we've used for coding agents, and
        exposes it to any MCP client. CUA on its own isn't as efficient for
        coding agents. That's the whole point.
      </section>

      <section className="intro-command" id="setup">
        <CommandPill />
      </section>

      <div className="col">
        <section className="how-section" id="how-section">
          <div>
            <h2 className="statement-heading">How it works</h2>
            <p className="how-copy">
              MECUA runs locally on Apple Silicon macOS (about 247 MB). Any
              MCP-capable client, including Claude Code and opencode, talks to it
              over stdio. The agent sees the screen, reads the accessibility
              tree, and drives the mouse and keyboard through Codex Computer
              Use. Verified opening Calculator, entering 17 × 23, reading 391
              from the accessibility tree, and taking a screenshot. Nothing
              leaves your Mac except the model API call your client already
              makes.
            </p>
          </div>

        </section>

        <section className="safety-section" id="safety-section">
          <h2 className="statement-heading">Safety by default</h2>
          <div className="safety-list">
            <article className="safety-row">
              <div className="safety-rule" aria-hidden="true" />
              <h3 className="safety-title">Your data stays on your Mac</h3>
              <p className="safety-body">
                MECUA runs as a local process on Apple Silicon macOS (about
                247 MB). Screenshots, keystrokes, and accessibility data never
                touch a server we control. The only network traffic is the
                model API call your client already makes.
              </p>
            </article>

            <article className="safety-row">
              <div className="safety-rule" aria-hidden="true" />
              <h3 className="safety-title">
                Asks before anything irreversible
              </h3>
              <p className="safety-body">
                Purchases, message sending, deletion, account changes,
                credential entry, and CAPTCHAs always require your explicit
                approval.
              </p>
            </article>

            <article className="safety-row">
              <div className="safety-rule" aria-hidden="true" />
              <h3 className="safety-title">Captures on demand</h3>
              <p className="safety-body">
                Screenshots are taken only when an agent requests one. The
                server doesn't record your screen in the background.
              </p>
            </article>

            <article className="safety-row">
              <div className="safety-rule" aria-hidden="true" />
              <h3 className="safety-title">Standard macOS permissions</h3>
              <p className="safety-body">
                Codex Computer Use requires the same Accessibility and Screen
                Recording permissions any automation tool requires. Grant them
                once in System Settings → Privacy &amp; Security.
              </p>
            </article>
          </div>
        </section>
      </div>

      <section className="closing-section">
        <h2 className="statement-heading">
          Give your agent
          <br />
          a mouse and a keyboard.
        </h2>
        <div className="closing-pill-wrap">
          <CommandPill />
        </div>
      </section>

      </main>

      <footer className="col site-footer" id="footer-links">
        <div className="footer-links-col">
          <p className="footer-label">Explore</p>
          <nav className="footer-nav" aria-label="Footer links">
            <a href="#setup">Setup</a>
            <a href="#how-section">How it works</a>
            <a href="#safety-section">Safety</a>
            <a
              href="https://github.com/ChloeVPin/Mecua"
              target="_blank"
              rel="noopener noreferrer"
            >
              GitHub <span aria-hidden="true">↗</span>
            </a>
          </nav>
        </div>

        <div className="footer-legal-col">
          <p className="footer-credit">
            Made by{' '}
            <a
              href="https://x.com/chloevalesquez"
              target="_blank"
              rel="noopener noreferrer"
            >
              Chloe V
            </a>
          </p>
          <p className="footer-copyright">
            © 2026 MECUA · MIT License ·{' '}
            <a
              href="https://github.com/ChloeVPin/Mecua/blob/main/CHANGELOG.md"
              target="_blank"
              rel="noopener noreferrer"
            >
              {`v${__MECUA_VERSION__}`}
            </a>
          </p>
          <p className="footer-disclaimer">
            Unofficial, personal-use packaging of Codex Computer Use for local
            MCP clients. MECUA is independent and not affiliated with, or
            endorsed by, OpenAI.
          </p>
        </div>
      </footer>
    </>
  )
}
