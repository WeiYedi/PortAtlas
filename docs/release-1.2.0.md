# Port Atlas 1.2.0

Port Atlas 1.2.0 expands application identification and introduces configurable observation thresholds
with reproducible quality checks.

## Highlights

- Three observation policies: low-noise, balanced and high-coverage.
- Explainable listener scores based on identity confidence, bind scope, port ownership, process class
  and historical growth.
- 2,008 exact application aliases and 82 software-family patterns across Windows, Linux and macOS.
- Product, file-description, company and executable-path fallbacks for unknown or versioned processes.
- System-process impersonation checks based on executable paths.
- Browser discovery-port noise suppression, macOS listener normalization and service-port ownership checks.
- Dashboard controls for switching observation thresholds without resetting the session.
- Local listener-port history with application, address, first/last observation and usage counters.
- History-based attention for new applications, unknown applications and previously unseen app ports.
- Observe, pause and clear controls govern sampling and history together.
- Clear observation resets the current view, observer baseline and history file.
- The data-folder shortcut is available in the top-right toolbar.

## Application identity

The identity catalog prioritizes normalized executable aliases, then software families, product metadata,
file descriptions and finally technical process names. Each result records its source and confidence so
the signal rules can distinguish exact matches from inferred identities.

## Compatibility

- Windows supports Windows PowerShell 5.1 and PowerShell 7.
- Linux and macOS require PowerShell 7 and their documented collection tools.
- State-advancing sampling continues to use `POST /api/snapshot`.
- Existing configuration file names and schema shape remain compatible.

## Validation

- PowerShell parser, JavaScript syntax, JSON parsing and duplicate-key checks.
- Fixture-based parser and rule tests.
- Labeled signal regression metrics for all three thresholds.
- Live tests on Windows with Windows PowerShell 5.1 and PowerShell 7.
- GitHub Actions on Windows, Linux and macOS.
- Desktop and narrow-screen browser interaction tests.

## Repository hygiene

- Browser automation uses isolated system-temporary profiles and removes them after each run.
- Project-local screenshot output is rejected.
- Generated screenshots are not committed to the repository.
