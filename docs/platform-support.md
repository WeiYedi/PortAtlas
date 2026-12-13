# Platform Support

## Windows

Tested on Windows with:

- Windows PowerShell 5.1.
- PowerShell 7.
- IP Helper API native collector.
- `netstat` fallback.

Known applications include Windows services, browsers, WPS Office, messaging clients and developer runtimes.

## Linux

Required commands:

- `pwsh`
- `ss`
- `ps`

Process aliases cover common system daemons, web/database servers and container runtimes. The parser is validated against IPv4, IPv6, TCP and UDP fixtures.

## macOS

Required commands:

- `pwsh`
- `lsof`
- `ps`

Application aliases cover macOS services, browsers and Docker. The machine-readable `lsof -F` output is parsed and covered by fixtures.

## Not a remote scanner

Port Atlas only enumerates ports known to the local operating system. It does not connect to arbitrary remote hosts or perform network discovery.
