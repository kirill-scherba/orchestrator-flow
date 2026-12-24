# orchestrator-flow

A workflow language for editing the scenario configuration of `orchestrator-watchdog`.

**CLI prototype.** Start with the [16-scenario example](examples/workflow.flow). The Haskell CLI (`oflow`) supports `outline`, `check`, `encode`, `decode`, `graph` and `fmt`. The files here do not run agents or change a board.

## Quick start

Run from the project root with GNU Make and Docker. The first build downloads GHC and libraries into a Docker image. Subsequent builds reuse the image.

```sh
make build
make test
make run
.build/oflow --version
.build/oflow --help
```

The binary is written to `.build/oflow`. The run target previews the example in Docker. On a compatible Linux host you can also run it directly.

```sh
.build/oflow check examples/workflow.flow
.build/oflow check - < examples/workflow.flow
.build/oflow outline examples/workflow.flow
.build/oflow outline - < examples/workflow.flow
```

The preview shows section headings, attached `##` descriptions and rule headers indented by four spaces. It skips prompts and hooks. It relies on indentation and cannot validate syntax or predict runtime behavior.

## Reading a workflow

```text
Backlog:
    plan_approved_to_ready: plan/approved -> Ready

Ready:
    ## AI executes the task: writes code, tests, creates a PR
    developer: plan/approved -> InProgress
        agent master
        model $KIMI
        prompt $DEVELOPER
        on_start status InProgress
        on_complete action detect_pull_request
```

The first rule moves an approved item to Ready. The second describes the developer scenario. Its agent is **master**. The arrow records the target column. The explicit start hook tells the watchdog when to change the status. The [full example](examples/workflow.flow) defines the constants and common defaults.

Try changing the developer model without changing the reviewer, then find every rule that can match a card in review. These are the editing tasks the language should make easy.

## Workflow graphs

```sh
make graph
.build/oflow graph examples/workflow.flow --agents --labels
.build/oflow graph examples/workflow.flow --compact --format dot
.build/oflow graph examples/workflow.flow --show-disabled --format ascii
.build/oflow graph examples/workflow.flow --scenario developer
```

Mermaid is the default. Use a fenced mermaid block in a compatible Markdown viewer.
The SVG backend needs Graphviz on PATH. Run `make graph` to use the bundled Docker
version and write `.build/workflow.svg`. The other formats need no extra tools.
Use `graph --help` for the full syntax. Use `-` to read stdin.

By default the graph shows enabled scenarios as nodes between source and target.
Compact mode moves board scenario names to edges. Explicit selection includes
disabled rules. Dashed edges mark disabled scenarios. Schedule and after-merge
triggers stop at their tasks. Only declared targets are shown, not transient
start hooks, error handling or inferred effects. Graphs exclude settings and prompts.

## Workflow checks

`check` parses the full document without reading environment variables or running agents. It prints "Workflow OK" on success. An error returns a nonzero exit code and shows the source line and column on stderr. Diagnostics may include sensitive input. Use sanitized examples when sharing output.

After parsing, check reports unknown status aliases and constants, duplicate definitions and fields, invalid defaults and contradictory label conditions in source order. It checks disabled scenarios too. A unique one-character correction is suggested when available. Quoted status names and unmapped terminal names are literal. This does not check live board columns, provider availability or the watchdog infrastructure schema.

## Encode a workflow

Run `make example` to build `.build/example.json` with synthetic values for every environment reference. This file is for inspection only.

For a trusted workflow with the required variables set, generate a private candidate in a fresh directory.

```sh
umask 077
.build/oflow encode workflow.flow > candidate.json
```

Use `-` for stdin. The encoder emits compact UTF-8 JSON in source scenario order. Missing variables and invalid workflows fail before any JSON is written. The shell still truncates the destination before running the command. Do not share generated files or run untrusted workflows with sensitive environment variables. Review the order, settings and credentials before deployment. Encoding never restarts the watchdog.

## Import a watchdog configuration

```sh
make example
.build/oflow decode .build/example.json > .build/imported.flow
.build/oflow check .build/imported.flow
```

Use `decode -` for stdin. Real configurations contain secrets. Decoding copies literal values into the output, including tokens and webhook URLs. Use a private directory with restrictive permissions. Never commit real imports.

The decoder groups rules by source column or trigger in first-seen order and keeps order within groups. It moves prompts into constants and factors shared retry and failure settings into defaults. It checks a full re-encode before writing output. Object key order and explicit scenario `disable: false` are ignored in this comparison. Array order is significant. Duplicate keys and unrepresentable documents fail without output. Original constant names, environment references and ordinary comments cannot be recovered from JSON.

## Format source

```sh
.build/oflow fmt examples/workflow.flow > .build/formatted.flow
.build/oflow fmt - < .build/formatted.flow
```

The formatter accepts valid Flow and writes to stdout. It normalizes spacing,
line endings and repeated blank lines. It keeps comments, string contents,
constant references and environment expressions. Existing structural indentation
must be valid. It checks stability and compares encodings with synthetic variable
bindings before emitting output. It never reads variable values or edits the input.

Use distinct input and output paths. Shell redirection truncates the destination before the tool runs. Keep inputs and outputs private because they can contain credentials.

## Project notes

- [Context and scope](docs/CONTEXT.md)
- [Language reference](docs/LANGUAGE.md)
- [Architecture and compatibility](docs/DESIGN.md)
- [Status and next steps](docs/STATUS.md)

## Packages and agent skill

Each push, pull request and manual run builds and tests five native targets.
Only a tag push packages binaries. A matching v-prefixed version tag publishes all five archives and checksums to [GitHub Releases](https://github.com/kirill-scherba/orchestrator-flow/releases) after every target succeeds. For the Actions artifacts select
the artifact for your system and extract the outer Actions ZIP first.

| Target | Archive | Build |
| --- | --- | --- |
| linux-amd64 | tar.gz | Static Linux x86-64 |
| linux-arm64 | tar.gz | Static Linux ARM64 |
| macos-amd64 | tar.gz | Intel Mac |
| macos-arm64 | tar.gz | Apple Silicon |
| windows-amd64 | zip | Windows x64 |

Each archive has a SHA-256 sidecar. For example, on Linux x86-64 run

```sh
sha256sum -c oflow-linux-amd64.tar.gz.sha256
tar -xzf oflow-linux-amd64.tar.gz
cd oflow-linux-amd64
./oflow check examples/workflow.flow
./oflow graph examples/workflow.flow --scenario developer --agents
```

On macOS use `shasum -a 256 -c` with the corresponding checksum file.
On Windows compare `Get-FileHash .\oflow-windows-amd64.zip` with the checksum,
extract the ZIP and run `.\oflow.exe check examples/workflow.flow` from its folder.
The packages are unsigned. SVG requires Graphviz on PATH on every platform.
No live configuration is bundled.

On Linux, `make test package` builds and tests the native static package.
On macOS and Windows use `cabal update`, `cabal build exe:oflow test:flow-tests` and
`cabal test test:flow-tests` with GHC 9.6.7. The workflow copies the executable from
`cabal list-bin exe:oflow` into .build before invoking test/package.sh.

The [agent skill](skills/orchestrator-flow/SKILL.md) covers scenario edits and
verification. The archive includes a self-contained skills/orchestrator-flow
directory with the language reference. Register that directory in the agent's
skill loader and put oflow on its PATH. No agent is configured automatically.
The package smoke test extracts the scenario from the skill and applies it to
a temporary copy of the example. It checks, formats and diagrams the result.
