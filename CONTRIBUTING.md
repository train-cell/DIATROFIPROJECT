# Contributing to DIATROFIPROJECT

Thank you for your interest in contributing to **The DIAτροφή Project**! This app is an offline-first, deterministic iOS athletic nutrition, recovery, and BYOK AI coaching assistant.

## Ground Rules

- **Offline-first & privacy:** Personal meal plans (`plan.json`, `Resources/plan.json`), health metrics, and Keychain credentials must stay strictly on-device. Never commit personal dietary plans, API keys, or biometric exports — use [`Resources/plan.sample.json`](Resources/plan.sample.json) and synthetic test fixtures.
- **50/50 deterministic boundary:** Keep schedule resolution, macro hydration, TDEE math, and hydration targets deterministic in `Domain/`. Generative AI (`Services/AI/`) acts only as a bounded BYOK assistant validated through `AICoachResponseValidator`.
- **Swift 6 strict concurrency & tests:** New domain logic and bug fixes should include unit tests, and `swift test` must stay green.

## Development Setup

### Prerequisites
- macOS Sonoma (14.0+) or newer
- Xcode 16.0+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

### Local Workflow
```bash
git clone https://github.com/train-cell/DIATROFIPROJECT.git
cd DIATROFIPROJECT
cp Resources/plan.sample.json Resources/plan.json
cp Resources/plan.sample.json plan.json
xcodegen generate
swift test
```

## Before Opening a Pull Request

- [ ] `swift test` passes cleanly (and Xcode tests pass if UI/HealthKit code changed).
- [ ] No personal `plan.json`, API keys, Apple team IDs, or personal biometric data in the diff.
- [ ] `CHANGELOG.md` updated for user-facing changes.
- [ ] `README.md` updated if setup, configuration, or architecture changed.
- [ ] Offline-first & Keychain privacy guarantees preserved.

## Ways to Help

- Open a [Bug Report or Feature Request](https://github.com/train-cell/DIATROFIPROJECT/issues/new/choose).
- Share training/nutrition workflow ideas or ask questions in [GitHub Discussions](https://github.com/train-cell/DIATROFIPROJECT/discussions).
- Pick up an issue labeled `good first issue` or `help wanted`.
