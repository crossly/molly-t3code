# Security Policy

## Security Architecture

**Molly T3Code（茉莉 T3Code）** is a local-first HarmonyOS native client for **T3 Code Protocol v2**:

- **Zero Telemetry & Zero Third-Party Tracking**: No analytics, ad SDKs, or cloud content database. Conversations, code diffs, and terminal streams go directly to the T3 Code host you pair with.
- **RFC 9449 ES256 DPoP**: Hardware/system-backed P-256 key generation via `@kit.CryptoArchitectureKit` with sender-constrained proof headers for `/oauth/token` and WebSocket upgrade tickets (`ath = sha256(wsTicket)`).
- **Local-First Route Selection**: Automatically prefers direct LAN or Tailscale routes over cloud relay and upgrades seamlessly when local routes become reachable.
- **Strict Privacy Gate**: No LAN probing, WebSocket connections, sensor listeners, or background tasks run prior to explicit user privacy consent. Withdrawing consent immediately stops all background timers, disconnects hosts, and pauses sensors.
- **Diagnostic Log Sanitization**: Tokens, JWTs, OAuth nonces, email addresses, and private relay subdomains are automatically redacted before writing to system `hilog` or clipboard diagnostic reports.
- **Clean Sign-Out**: Signing out of a T3 Account immediately clears persisted tokens, cloud-synced relay records, and embedded ArkWeb cookies.

## Reporting a Vulnerability

If you discover a security vulnerability, please **do not** open a public GitHub Issue with exploit details.

Instead, report it privately via GitHub Security Advisories (`Security -> Advisories -> Report a vulnerability`) or email the maintainer with:
1. Affected version / commit SHA and HarmonyOS API level.
2. Clear reproduction steps or proof-of-concept.
3. Expected security impact.

We aim to acknowledge reports within 48 hours and provide a fix or mitigation promptly.
