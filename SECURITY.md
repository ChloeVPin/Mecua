# Security

Mecua lets an agent operate your Mac. Treat it like handing someone your keyboard.

## Boundaries

- macOS permissions are the hard boundary. Grant Accessibility and Screen Recording
  only to **Codex Computer Use**, and only on machines you control.
- The skill asks agents to confirm purchases, sending, deletion, account changes,
  credential entry and CAPTCHAs. These are instructions, not enforcement.
- Use one agent per desktop. The wrapper has no global lock.
- Mecua copies no credentials, tokens, sessions or configuration from Codex.

## Reporting

Please report vulnerabilities privately through
[GitHub security advisories](https://github.com/ChloeVPin/Mecua/security/advisories/new),
not public issues.
