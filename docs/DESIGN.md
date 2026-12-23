# Design

## Pipeline

Parse with source spans, resolve constants and aliases, apply defaults, validate, then encode typed scenarios. Decode JSON through the same domain model and print canonical source. Keep file access in the CLI. Candidate libraries are Megaparsec, Aeson, prettyprinter and QuickCheck.

Represent board, scheduled and after-merge triggers as separate constructors. Store scenario identity separately from trigger and action. Track explicit field presence when it matters. Keep hooks independent from the target status. Use ordered sequences for rules and labels.

## File contract

Encode validates a standalone document. It flattens settings, preserves scenario order using Aeson Series and omits disable when false. Board sections group scenarios, so the decoder keeps first-seen group order and source order within each group. It compares re-encoded JSON recursively, ignoring object order and explicit false scenario disable flags. Decode returns source text and has no file or network side effects. No base file is read. Environment references resolve only during encoding. The CLI passes referenced variables to a pure encoder.

Check and fmt do not write the input. Send diagnostics with file, line, column and rule name to stderr. Return nonzero on failure and emit no partial configuration. The CLI cannot protect a file already truncated by shell redirection.

## Acceptance tests for the implementation

1. Decode and re-encode the fixture against a sanitized reference. Compare parsed managed values, preserving array order. Check unmanaged values separately with synthetic credentials.
2. Change only developer.model. Assert a one-field semantic diff.
3. Check task_maker start versus target, manager_merge_pr self-transition, and merchant_execute label timing.
4. Preserve embedded quotes, Unicode, literal placeholders, disabled rules and omitted optional fields.
5. Test invalid indentation, unknown fields, duplicate names, missing constants and contradictory labels.
6. Verify formatter idempotence. JSON retains `##` descriptions but loses ordinary comments, constant names and source layout. Round-trip equality applies to configuration semantics.

## Source tree

[Flow.AST](../src/Flow/AST.hs) stores declarations and fields in source order.
Keep duplicates so the checker can report both locations. Offsets count characters
from zero and exclude the end position. References remain unresolved during parsing.

The section determines the scenario header type.

| Section | Header | Meaning |
| --- | --- | --- |
| Board | Scenario Transition | Label conditions and target column |
| Schedule | Scenario Hours | Interval in hours |
| AfterMerge | Scenario () | No additional trigger data |

The source column belongs to the board section. Start and completion hooks live
in the field list independently of the target. Check duplicate fields before
calling effectiveType. It infers bridge only for an omitted type without an agent.
The outline preview remains independent to tolerate partially edited input. Flow.Parser.parseFlow returns either a formatted diagnostic or a Workflow.

## Semantic checks

Flow.Validate collects aliases and constants across the whole file before checking
uses. This permits forward references. Scenario names share a single namespace
across board, schedule and after-merge sections, including disabled rules.
Hook uniqueness is per phase and nested key. Issues use source offsets and are
sorted before display. A constant reference currently points to its enclosing
field. This pass does not resolve secrets or contact the watchdog.
