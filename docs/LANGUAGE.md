# Workflow language draft 0.1

This draft covers the [example](../examples/workflow.flow). It describes configuration data. Runtime order and rule selection belong to the watchdog.

## Layout

UTF-8, four spaces per level. A section starts at column one. Scenario headers use four spaces and fields use eight. A single `#` starts an ordinary comment. Blank lines and ordinary comments break description blocks. A # inside a string is literal. No inline comments. Names are case-sensitive. Reject duplicate sections, scenario names (even across sections), constants and fields.

## Scenario descriptions

```text
Ready:
    ## Expand the issue into an implementation plan.
    ## Save the plan on the issue.
    task_maker: plan/improve & !plan/approved -> InReview
```

Place consecutive `##` lines directly above a scenario at the same indentation, including disabled scenarios, schedules and after-merge triggers. Remove the marker and one optional space, then join the lines with LF to form the JSON `description`. A bare `##` represents an empty line. Without a block, omit the field. Decode each line back to a separate marker. Treat the text literally, without constant expansion. The planned checker rejects detached blocks and explicit `description` fields.

## Settings preview

The [example](../examples/workflow.flow) proposes a full document. Flatten the six fields under `settings:` into the JSON root, including `$schema`. Other infrastructure sections map to objects of the same name. Indent nested objects and quote dynamic keys. Use JSON arrays for lists. Bare durations and enum names are strings. The proposed `env("NAME")` syntax references a string supplied at encode time. Missing variables must fail encoding. The preview never reads the environment.

The CLI currently skips these sections in outlines. The example uses synthetic repository names, endpoints and command arguments. It is a layout study, not a deployment configuration.

## Status names

`statuses:` maps JSON keys to exact board strings using `key = "value"`. A reference uses the key in PascalCase: `in_review` becomes `InReview` and resolves to the board string `"In review"`. Reject alias collisions. Quoted board strings are also valid. In the terminal list only, an unmapped identifier denotes its literal name, as with Icebox.

`terminal: Done, Bugfix, Failed, Icebox` supplies the ordered terminal_statuses array. A terminal name needs no outgoing rule. Keep the status dictionary and terminal list independent.

## Board rules

```text
InReview:
    manager_merge_pr: plan/approved & ai/approved & !approved -> InReview
        agent manager
        model $DEEPSEEK_FLASH
        prompt $MANAGER_MERGE_PR
```

| Source | JSON |
| --- | --- |
| Section name | trigger_status |
| Scenario name before the colon | Key under scenarios |
| Positive labels joined by & | required_labels, in order |
| Labels prefixed with ! | without_labels, in order, without ! |
| Target after -> | next_status |
| Optional disabled before the name | disable set to true |

Bare identifiers use letters, digits and underscores. Bare labels also allow slash, dot and hyphen. Use JSON strings for labels containing spaces or punctuation. All conditions must hold. A missing negative list stays absent. Reject contradictory labels. No OR expansion. A self-transition retains the target field and may still run an agent or change labels.

## Other triggers

```text
schedule:
    disabled discover_code: every 24h
        projects matrica, own
        agent falconer

after_merge:
    disabled publish_marketing:
        projects own
        agent baron
```

These fragments illustrate headers. The first emits trigger.type = schedule and trigger.schedule.every = "24h". Accept a positive integer followed by h in this draft. The second emits only trigger.type = after_merge. Neither implies a board status. Disabled scenarios stay in the output.

## Fields

- `defaults:` supplies retry (nonnegative integer) and on_failure (string) to all rules. Explicit values override defaults. Decode may factor out a field only when present with the same value in every rule.
- String fields are type, agent, model, prompt, merge_method and on_failure. Use a bare token, a JSON string or a constant reference. An explicit type always wins. After resolving defaults, infer `type bridge` only when both `type` and `agent` are absent. With an agent, leave an omitted type absent. When printing Flow, omit `type bridge` only when the same rule would infer it. Keep `type merge` explicit.
- delete_branch, pull_main and remove_worktree take true or false. projects takes a comma-separated string list.
- on_start and on_complete take a nested field and its value. The fixture uses status (status reference), action (string) and add_labels (comma-separated list). Merge distinct nested keys into one object. Reject duplicate nested keys.
- `on_start status InProgress` sets on_start.status independently of next_status. For task_maker the start status is In progress and the target is In review.
- Unsupported fields or triggers in the three managed sections must produce diagnostics before output. Never silently discard data.

## Constants

```text
const KIMI = "ollama-cloud/kimi-k2.7-code"
const DEVELOPER = "Read issue #{issue_number} in {owner}/{repo}."
```

Use `$NAME` as a whole string field value. Resolve forward references after parsing. Names use uppercase ASCII letters, digits and underscores, starting with a letter. Definitions take JSON string literals with standard escapes, including \n. No recursive expansion or interpolation inside quotes. Preserve watchdog placeholders verbatim. Undefined names are errors. Triple-quoted strings and includes remain proposals.
