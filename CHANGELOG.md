# Changelog

All notable changes to this project are documented here.

## [1.3.0](docs/release-1.3.0.md) - 2026-12-13

### Changed

- Redesigned the observation area into a unified header, threshold panel, signal section and summary stack
  that adapts cleanly from wide desktop layouts to narrow screens.
- Moved the history-folder action into the local port history card and aligned its title, count, status,
  path and action with the surrounding interface.
- Increased the default sampling interval from 2.5 to 5 seconds and extended short-interval snapshot reuse.
- Stopping the service through the control script now requests a graceful save before any forced fallback,
  preserving local port history.

### Performance

- Reduced steady-state sampling from roughly 170 ms to about 57 ms on the reference workstation.
- Removed complete port-detail construction and serialization from every snapshot; details now load on demand.
- Precomputed port-range lookup, cached normalized application-history keys and streamlined alert selection.
- Reduced a typical snapshot response from roughly 16 KB to about 8 KB.

### Fixed

- Restored normal page-wheel scrolling while the pointer is over the observation sidebar.
- Prevented the threshold controls from wrapping into the signal column at intermediate viewport widths.
- Kept the local history title and count on one visual line and gave long paths a dedicated labeled block.

## [1.2.0](docs/release-1.2.0.md) - 2026-12-13

### Added

- Explainable signal risk scoring based on identity confidence, exposure, port semantics,
  process class and historical surge behavior.
- Low-noise, balanced and high-coverage observation thresholds with functional dashboard controls.
- A labeled signal regression set with accuracy, precision, recall and F1 gates for every threshold.
- Software-family, product, description, company and executable-path fallbacks for application names.
- Expanded process classes and aliases for development, remote administration,
  peer-to-peer, database, container, server and common desktop software.
- Expanded application identity coverage to 2,008 exact aliases and 82 software-family patterns.

### Changed

- Unknown loopback listeners can appear as low-risk candidates in broader thresholds.
- Service-port matching now considers the owning process instead of suppressing every recognized app.
- Application confidence and identity source are exposed in signal details.
- Local listener-port history with application, address, first/last observation and usage counters.
- History-driven attention for new applications, unknown applications and previously unseen app ports.
- Observe, pause and clear controls now govern sampling and history together.
- Clear observation resets the observer and history file; the folder shortcut remains in the top-right toolbar.
- UI automation uses isolated system-temporary Chrome profiles, rejects project-local screenshot
  output, and removes all generated profiles after each run.
- Removed committed and generated screenshots from the repository.

## [1.1.1](docs/release-1.1.1.md) - 2026-12-13

### Fixed

- Recognize macOS TCP listeners after normalizing `lsof`'s `LISTEN` state to `LISTENING`.
- Use one shared listener predicate instead of maintaining duplicate server-side logic.
- Pass a concrete protocol when creating connection-surge signals.
- Read configuration keys with casing that matches the JSON files.
- Locate Windows `netstat.exe` through the system directory instead of `SystemRoot`.

### Security

- Verify the running server's script path, PowerShell process, command line and port before
  treating it as Port Atlas.
- Refuse to stop an unverified process or open a page for an unverified service on the configured port.
- Require `POST` for state-advancing snapshot sampling and reject cross-site browser requests.
- Bound HTTP request lines and total headers, with a shorter slow-client timeout.
- Pin GitHub Actions checkout to an immutable commit and use read-only workflow permissions.

### Changed

- Replace the internal release work log with user-facing release notes.
- Add a static validation job for PowerShell syntax, JavaScript syntax and configuration parsing.
- Document responsibility for reviewing AI-assisted contributions before merge.

## [1.0.1] - 2026-12-13

### Fixed

- Restarted the sampling and rate baseline when beginning a new observation session.
- Prevented stale process metadata after PID reuse while releasing process handles on every failure path.
- Stopped counting connected UDP clients as listening or externally exposed endpoints.
- Prevented macOS process names from leaking between `lsof` PID blocks.
- Removed polling overlap and the stop/resume race in the dashboard.
- Preserved server availability when a browser disconnects before a response completes.

### Changed

- Signal persistence, cooldown, surge and privileged-port thresholds now use `config/signal-rules.json`.
- Session reset now requires a same-origin `POST` request.
- Loopback Host headers and non-loopback bind addresses are rejected by the local HTTP server.
- Hidden dashboard tabs stop polling and resume immediately when visible again.
- Rapid requests and multiple tabs reuse a recent snapshot instead of advancing the observation state repeatedly.

### Performance

- Consolidated per-port aggregation into one endpoint pass.
- Resolved each PID at most once per snapshot and added bounded process metadata caches.
- Cached static dashboard assets and prevented unbounded log growth.
- Added low-frequency garbage collection maintenance to keep native handle counts stable during long runs.

## [1.0.0] - 2026-12-12

### Added

- Native Windows, Linux and macOS port profiles.
- Data-driven signal rules, system process lists, browser lists and application aliases.
- Linux `ss` and macOS `lsof` parsers with fixture-based tests.
- Three-state monitor control: keep observing, pause and stop.
- Per-category external-listener dialogs.
- Responsive local web dashboard with automatic signal cleanup.

### Changed

- Fixed 12-range port partitioning instead of adaptive boundaries.
- Platform and collector information shown in the dashboard header.
- Known Windows applications expanded with broader service hints.
- Reduced false positives for loopback listeners, browser UDP noise and common service ports.
