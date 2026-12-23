# orchestrator-flow

A workflow language for editing the scenario configuration of `orchestrator-watchdog`.

**CLI prototype.** Start with the [16-scenario example](examples/workflow.flow). The Haskell CLI (`oflow`) currently supports `outline`. The files here do not run agents or change a board.

## Quick start

Run from the project root with GNU Make and Docker. The first build downloads GHC and libraries into a Docker image. Subsequent builds reuse the image.

```sh
make build
make test
make run
```

The binary is written to `.build/oflow`. The run target previews the example in Docker. On a compatible Linux host you can also run it directly.

```sh
.build/oflow outline examples/workflow.flow
.build/oflow outline - < examples/workflow.flow
```

The preview shows section headings, attached `##` descriptions and rule headers indented by four spaces. It skips prompts and hooks. It relies on indentation and cannot validate syntax or predict runtime behavior.

## Reading a workflow

```text
Backlog:
    plan_approved_to_ready: plan/approved -> Ready
        type bridge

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

## Proposed CLI

```sh
oflow decode config.json > workflow.flow
oflow check workflow.flow
oflow fmt workflow.flow > formatted.flow
oflow encode workflow.flow --base config.json > candidate.json
```

Use distinct input and output paths. Shell redirection truncates the destination before the tool runs. Keep the base and candidate private because they can contain credentials.

## Project notes

- [Context and scope](docs/CONTEXT.md)
- [Language reference](docs/LANGUAGE.md)
- [Architecture and compatibility](docs/DESIGN.md)
- [Status and next steps](docs/STATUS.md)
