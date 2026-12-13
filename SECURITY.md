# Security Policy

Port Atlas only listens on `127.0.0.1` and does not upload collected data.
The local HTTP server rejects non-loopback `Host` headers, limits request time, and requires a same-origin
`POST` request before resetting an observation session or advancing snapshot sampling.

The launcher treats `/api/health` as untrusted input. Before reusing or stopping an instance, it verifies
the responding PowerShell process, command line, server script path and listening port.

## Reporting

Do not publish a working exploit or sensitive machine details in a public issue. Report a vulnerability privately to the repository maintainer with:

- affected version,
- platform and PowerShell version,
- reproduction steps,
- expected and actual behavior.

## Scope

Security reports are especially relevant to:

- non-loopback HTTP exposure,
- command injection through process or port data,
- unsafe config parsing,
- incorrect privilege-port classification that could cause destructive advice.

Port Atlas is a monitoring aid, not an antivirus or firewall.
