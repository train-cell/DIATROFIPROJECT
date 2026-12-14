# Security Policy

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security or privacy vulnerabilities. Report them privately via **Security → Report a vulnerability** (GitHub Security Advisories).

We aim to acknowledge reports within 72 hours and deliver a fix or mitigation promptly for confirmed issues.

## Security & Privacy Model

- **Offline-first health data:** Nutrition logs, supplement schedules, and HealthKit recovery data stay on-device.
- **BYOK Gemini API keys:** User-supplied API keys are stored exclusively in the iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and sent via the `x-goog-api-key` HTTP header (never query parameters or source files).
- **Local telemetry:** Diagnostics are written strictly to a rotating local JSONL file and respect the user's privacy kill-switch with zero network egress.

## Supported Versions

| Version | Supported |
| ------- | --------- |
| 2.0.x   | Yes       |
| < 2.0   | No        |
