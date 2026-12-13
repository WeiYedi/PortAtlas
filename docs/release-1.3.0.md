# Port Atlas 1.3.0

Port Atlas 1.3.0 completes the observation workspace redesign and substantially reduces the cost of
continuous monitoring.

## Highlights

- A unified observation header, threshold selector, signal area, external-listener summary and local
  port-history card.
- Responsive layouts that remain readable from wide desktops through single-column narrow screens.
- The history-folder action now belongs to the local port-history card, with a clearly labeled path block.
- Normal page scrolling works while the pointer is over the observation sidebar.
- Graceful service shutdown saves pending history before waiting for the process to exit.

## Observation workspace

The former mixed sidebar layout has been replaced with a consistent card system. Wide screens use a
compact summary stack beside the signal list; intermediate widths use a balanced two-column observation
layout; narrow screens collapse the summary cards into one or two columns without horizontal squeezing.

The threshold selector always occupies the full observation width. The local-history heading, count,
status, path and folder action use one typography and spacing system with the external-listener summary.

## Performance

- Default sampling interval increased from 2.5 to 5 seconds.
- Reference-workstation steady-state sampling reduced from roughly 170 ms to about 57 ms.
- Typical snapshot payload reduced from roughly 16 KB to about 8 KB.
- Port and process details are generated only when a range dialog requests them.
- Port-range selection uses a precomputed lookup instead of scanning definitions for every endpoint.
- Application-history keys are cached with resolved process metadata.
- Surge focus selection avoids sorting and rebuilding complete detail rows.
- Short-interval requests from multiple tabs reuse the completed snapshot.

## Reliability

- The stop control requests `POST /api/shutdown`, allowing the server to flush local port history.
- A verified process is given time to exit gracefully before the control script uses a forced fallback.
- Detail dialogs refresh against the selected range without replacing the current snapshot.
- Switching thresholds and clearing observation reset the relevant detail state cleanly.

## Compatibility

- Windows supports Windows PowerShell 5.1 and PowerShell 7.
- Linux and macOS require PowerShell 7 and their documented collection tools.
- State-advancing sampling continues to use `POST /api/snapshot`.
- Existing configuration file names and schema shape remain compatible.

## Validation

- PowerShell parser, JavaScript syntax, JSON parsing and duplicate-key checks.
- Fixture-based parser and rule tests.
- Labeled signal regression metrics for every observation threshold.
- Live tests with Windows PowerShell 5.1 and PowerShell 7.
- GitHub Actions on Windows, Linux and macOS.
- Browser interaction checks across wide, intermediate and narrow viewport sizes.
