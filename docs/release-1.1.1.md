# Port Atlas 1.1.1

Port Atlas 1.1.1 is a security and reliability release for the local monitoring service.

## Highlights

- Local service identity is verified from the process command line, server path and listening port
  before the launcher reuses or stops it.
- State-advancing snapshot sampling now requires a same-origin `POST` request.
- HTTP request lines, headers and slow clients are bounded to reduce local resource-exhaustion risk.
- macOS TCP listeners are correctly normalized and included in signal assessment.
- CI pins the checkout action to an immutable commit and runs with read-only repository permissions.

## Compatibility

- Windows requires Windows PowerShell 5.1 or PowerShell 7.
- Linux and macOS require PowerShell 7 with the platform tools listed in the README.
- Custom integrations that sampled with `GET /api/snapshot` must use `POST /api/snapshot`.
- Configuration schema and file names are unchanged.

## Verification

The release is validated by:

- PowerShell parser, JavaScript syntax and JSON parsing checks.
- Fixture-based parser and rule tests.
- Live local-service tests, including service identity, request limits, same-origin enforcement,
  disconnect recovery and listener signal lifecycle.
- GitHub Actions on Windows, Linux and macOS, starting the real local service on each platform.

## Security scope

Port Atlas remains a local monitoring aid. It does not scan remote hosts, expose the dashboard on
non-loopback interfaces, or provide a security verdict.
