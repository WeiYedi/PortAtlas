# Architecture

## Components

```text
Browser dashboard
       |
       | HTTP on 127.0.0.1
       v
src/server.ps1
       |
       +-- src/PortAtlas.Rules.psm1
       |      +-- platform detection
       |      +-- netstat / ss / lsof parsers
       |      +-- application aliases
       |      +-- signal assessment
       |      +-- port-profile validation
       |
       +-- config/
              +-- port profiles
              +-- signal rules
              +-- known services
              +-- application aliases
```

## Collection

- Windows uses `GetExtendedTcpTable` and `GetExtendedUdpTable`; `netstat -ano` is a fallback.
- Linux uses `ss -H -tuanp`.
- macOS uses `lsof -nP -iTCP -iUDP -FpcPnT`.

The collectors normalize records to:

```text
Protocol, LocalAddress, Port, RemoteAddress, RemotePort,
State, ProcessId, ProcessNameHint
```

## Snapshot lifecycle

1. Collect current endpoints.
2. Detect new endpoint fingerprints.
3. Evaluate listeners with the platform signal profile.
4. Score identity confidence, bind scope, port semantics, process class and history.
5. Build 12 range summaries and complete per-port rows.
6. Remove signals whose listener or port disappeared.
7. Apply the selected precision, balanced or recall threshold.
8. Return JSON to the browser.

Sampling is request-driven. Browser sampling uses `POST /api/snapshot` so simple cross-site image requests
cannot advance the baseline. Closing the page stops new samples; selecting Stop explicitly resets the
observation baseline.
Hidden pages stop polling. Requests that arrive within 2 seconds of a completed sample reuse that snapshot,
so multiple dashboard tabs do not advance the session baseline independently.

The server aggregates all ports in one endpoint pass, resolves each PID once per snapshot, bounds process
metadata caches, and runs occasional maintenance to release native handles during long-running sessions.

The launcher verifies the health response against the running PowerShell process, the exact
`src/server.ps1` command line and the requested port before reusing or stopping an instance.

Threshold changes use `POST /api/threshold?value=<policy>` and invalidate the cached snapshot.
Candidate signals are retained through the recall policy and filtered into the selected view, so
changing thresholds does not require rebuilding the observation session.

`src/PortAtlas.History.psm1` stores local listener-port history in
`runtime-data/application-port-history.json`. Records are keyed by platform, normalized application name
and executable-path hash. The file contains local listener metadata only. Writes are throttled outside
significant new-application/new-port events.

The absolute folder and file paths are derived from the current project root on every server start.
Moving the project therefore moves the runtime data path with it. Clearing observation resets both the
in-memory observer and the history file; resuming starts a new baseline.

Snapshot responses contain segment summaries only. Detailed process and port rows are built on demand by
`POST /api/bucket?id=<id>` while a detail dialog is open. This removes repeated detail construction and
serialization from the normal five-second sample loop.

## Extending a platform

1. Add a profile to all files in `config/`.
2. Add the platform to `Get-PortAtlasPlatform`.
3. Add a collector command and normalized parser in `PortAtlas.Rules.psm1`.
4. Add parser fixtures and rule-matrix cases.
5. Add the OS to the CI matrix.
