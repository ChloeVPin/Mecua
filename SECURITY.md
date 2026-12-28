# Security

Mecua lets an agent operate your Mac. Treat it like handing someone your keyboard.

## Boundaries

- macOS permissions are the hard boundary. Grant Accessibility and Screen Recording
  only to **Codex Computer Use**, and only on machines you control. Spaces also need
  both for the app your agent runs in, such as Terminal. Everything you run in that
  app can then see and control your screen, so leave them off if you don't use spaces.
- The skill asks agents to confirm purchases, sending, deletion, account changes,
  credential entry and CAPTCHAs. These are instructions, not enforcement.
- You allow each app once. Mecua keeps that in memory until you quit or restart your
  agent, also across chats, and asks again if you refused or the risk level changed.
- A space keeps an agent out of your way, not away from your data. It has the same
  apps, files, sign-ins and clipboard as the rest of your Mac.
- Agents can work at the same moment when each has its own space and its own app.
  On your own screen, let them take turns. The wrapper has no global lock.
- Mecua copies no credentials, tokens, sessions or configuration from Codex.

## Reporting

Please report vulnerabilities privately through
[GitHub security advisories](https://github.com/ChloeVPin/Mecua/security/advisories/new),
not public issues.
