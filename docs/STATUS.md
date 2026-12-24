# Status

## Current CLI

- Flow.Graph renders Mermaid, DOT and ASCII. The CLI uses Graphviz for SVG in Docker. Run make graph for the complete diagram.
- Flow.Format formats validated source and checks stability and semantic equivalence without resolving secrets.

- Flow.Encode implements standalone JSON generation. The 16 sample scenarios match the comparison snapshot by name after normalizing four explicit false disable flags. Scenario order differs. Both status sections match. Infrastructure uses synthetic values.
- Use make example for a sanitized candidate. The decode command imports ordered JSON and verifies a full round trip before returning source.

- Flow.AST defines the source tree and implicit bridge rule. Tests construct AST values directly. Flow.Parser uses Megaparsec to build this tree. The check command accepts files and stdin. Tests cover all three trigger forms, infrastructure, descriptions, hooks and invalid input.
- Flow.Validate checks references, duplicates, default keys and label contradictions. The CLI reports semantic errors together after a successful parse.

- Draft grammar and CLI contract documented.
- Example covers 16 scenarios: 13 board rules, two schedules and one after-merge trigger. Five are disabled.
- The example comes from a December 2026 workflow snapshot. It includes a draft of all 18 top-level keys. Repository lists, endpoints and OpenCode invocation are illustrative.
- Docker uses Debian Bookworm on amd64 and Trixie on arm64. Bookworm arm64 libc.a can overflow R_AARCH64_LD64_GOTPAGE_LO15 during static linking. The outline command previews descriptions and rule headers from files or stdin. Tests cover basic examples, a QuickCheck property and the full example output.

## Next milestone

1. Confirm status aliases, default handling and ordering requirements with the maintainer.
2. Check the watchdog loader for rule ordering, label matching and absent versus false behavior.
3. Evaluate editor and agent interfaces against the sanitized fixture.

No host configuration changes or automatic restarts are part of this milestone.

## Distribution

Tag pushes package Linux amd64 and arm64 static binaries, macOS Intel and
Apple Silicon binaries, and Windows x64. Each job tests its extracted archive
and uploads it with a SHA-256 checksum. Other runs only build and test.
The package includes the orchestrator-flow skill and its language reference.
The skill describes candidate editing, not activation.

## Release process

Set the Cabal and CLI versions together. Tag the tested commit with v followed
by the version. Each extracted binary must print the expected version and help.
The release job checks all five archives before creating a GitHub Release.
Branch builds never publish. The first release configured this way is v0.1.1.
