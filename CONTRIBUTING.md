# Contributing

## Before submitting a change

1. Keep generic behavior in `src/PortAtlas.Rules.psm1`.
2. Put OS-specific process names, ports and aliases in `config/`.
3. Add or update fixture lines in `tests/fixtures/` when changing a parser.
4. Run:

```powershell
pwsh -NoProfile -File tests/static-checks.ps1
pwsh -NoProfile -File tests/run-tests.ps1
```

For a live check:

```powershell
pwsh -NoProfile -File scripts/control.ps1 -Action start -NoBrowser
pwsh -NoProfile -File tests/run-tests.ps1 -BaseUrl http://127.0.0.1:18765/
pwsh -NoProfile -File scripts/control.ps1 -Action stop
```

## Rule changes

- Do not hard-code OS process lists in JavaScript or the HTTP server.
- Add aliases in `config/app-aliases.json`.
- Add service-port names in `config/known-services.json`.
- Add signal thresholds or process classes in `config/signal-rules.json`.
- Describe user-visible behavior changes in `CHANGELOG.md`.
- Keep server defaults data-driven; do not duplicate configured thresholds in the HTTP server.

## AI-assisted changes

AI tools may be used for drafting and refactoring, but the contributor submitting the change remains
responsible for its correctness, security, licensing and tests. Review generated code and text before
submitting, remove internal tool transcripts, and report the exact checks performed in the pull request.

## Pull requests

- Explain the affected platform and rule class.
- Include the exact tests run.
- Do not commit generated logs, PID files, browser profiles or screenshots.
- Use `tests/capture-ui.ps1 -NoScreenshot` for DOM validation, or let screenshot output go to the system temporary directory.
