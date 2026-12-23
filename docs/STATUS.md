# Status

## Design preview

- Draft grammar and CLI contract documented.
- Example covers 16 scenarios: 13 board rules, two schedules and one after-merge trigger. Five are disabled.
- The example comes from a December 2026 workflow snapshot. It excludes infrastructure settings.
- No Haskell executable, Docker build, automated test suite or editor integration yet.

## Next milestone

1. Confirm status aliases, default handling and the proposed --base contract with the maintainer.
2. Check the watchdog loader for rule ordering, label matching and absent versus false behavior.
3. Build a Docker-only Haskell development environment with a pinned compiler and dependency plan.
4. Implement a parser and check command first, followed by formatting and JSON conversion. Test against a sanitized fixture before integrating with the editor.

No host configuration changes or automatic restarts are part of this milestone.
