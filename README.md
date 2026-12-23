# orchestrator-flow

A workflow language for editing the scenario configuration of `orchestrator-watchdog`.

**Design draft.** Start with the [16-scenario example](examples/workflow.flow). The Haskell CLI (`oflow`) is planned. The files here do not run agents or change a board.

## Reading a workflow

```text
Backlog:
    plan_approved_to_ready: plan/approved -> Ready
        type bridge

Ready:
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
