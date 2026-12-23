# Context

Editing a GitHub Projects workflow currently requires navigating nested JSON with long prompts. The primary user wants to scan transitions by source column and expand one scenario to edit its labels, agent or hooks.

The existing watchdog owns scheduling, matching, repository locks, model calls and GitHub operations. Its JSON configuration remains the interface. The full example covers infrastructure and workflow. The CLI supports an outline preview and full-document validation, JSON encoding verified JSON import, workflow graphs and conservative formatting. Never commit the host configuration, tokens or webhook URLs.

## Decisions

- One rule defines one named scenario. No implicit second action.
- Group by source status. Keep scheduled and after-merge triggers separate.
- Move long strings to constants. Scenario names and agent names have independent meanings.
- Treat missing disable and false alike in the DSL. Preserve explicit false on an unchanged base scenario when possible.
- Write source, comments, diagnostics and documentation in English. Keep imported user strings verbatim, including the two Russian descriptions in the fixture.
- Use Haskell in Docker. Avoid installing compiler packages on the development host.

The first consumer is a person using a terminal. A future editor can fold bodies, show live board statistics separately, and invoke the same compiler on Apply. The host application owns validation against its installed watchdog version, backup, activation and restart.
