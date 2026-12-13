# Rule Reference

## Port profiles

Port boundaries are constants, not dynamically rebalanced. Each profile must contain exactly 12
contiguous ranges covering `0-65535`.

The platform detector normally uses the operating system. For packaging or diagnostics, set
`PORT_ATLAS_PLATFORM` to `windows`, `linux`, `macos` or `generic` to force a profile.

- Windows and macOS: four equal dynamic ranges from `49152`.
- Linux: dynamic/ephemeral activity is distributed across `32768-65535` using four broader bands.
- Generic: conservative fallback profile.

Run `tests/run-tests.ps1` after changing a range.

## Observation thresholds

`config/signal-rules.json` defines three policies:

| Policy | Purpose | Show score | High-risk score | Surge minimum |
| --- | --- | ---: | ---: | --- |
| `precision` | Low noise for background monitoring | 53 | 82 | 3.2x and 140 endpoints |
| `balanced` | Default everyday monitoring | 45 | 68 | 2.4x and 90 endpoints |
| `recall` | Incident review and troubleshooting | 28 | 62 | 1.8x and 60 endpoints |

Candidate signals are generated using the recall envelope and then filtered by the selected policy.
Changing the threshold therefore reuses the current session and does not advance the sampling baseline.

## Listener scoring

Every persistent new listener receives an explainable score from 0 to 100. Contributions include:

- Application identity confidence: exact alias and software family are stronger than product metadata;
  raw process names and unknown identities add more uncertainty.
- Exposure: loopback is treated differently from a specific external address or wildcard binding.
- Port semantics: privileged, dynamic/high, developer, remote-administration, proxy and commonly
  abused ports have separate weights.
- Service ownership: a known service port is compared with the owning process. A mismatch is stronger
  evidence than a match.
- Process class: databases, remote administration, peer-to-peer, containers and web servers
  are classified independently.
- System identity: a system-like process name is trusted only when its executable path is under the
  configured system directories. Name/path disagreement adds a strong impersonation risk.
- Protocol and stability: TCP external listeners and sustained listeners are scored differently from
  transient UDP discovery.

High-confidence suppression is limited to cases where exposure or ownership makes the event low-value:

- Recognized loopback listeners.
- Browser dynamic UDP listeners and common discovery ports such as mDNS/SSDP/LLMNR.
- System dynamic UDP listeners.
- Container-runtime dynamic UDP listeners.
- Trusted system processes using a service port that matches their expected role.

Unknown loopback applications are retained as low-score candidates so high-coverage mode can surface
them without flooding the balanced and low-noise views.

## History novelty

When local port history is enabled, listener scoring also considers:

- a new application identity,
- a new unidentified application,
- an application using a port absent from its own previous history,
- a protocol/port pair absent from the complete local history.
- rapid rotation through multiple new listener ports by the same application.

History increases attention but does not override exposure, privileged-port, identity or service-owner
checks. Disabling the feature removes these contributions from future assessments.

## Connection surge

Connection surge requires sufficient history, a median baseline and a policy-specific endpoint ratio.
The score combines the ratio over baseline, endpoint volume and current frequency. Low-noise mode ignores
small growth; high-coverage mode can identify a sustained rise earlier, at the cost of more false positives.

## Regression quality

`tests/fixtures/signal-cases.json` contains general, platform-specific, benign-noise and high-risk cases.
`tests/run-tests.ps1` computes accuracy, precision, recall and F1 for each policy and enforces quality gates.
These metrics validate the rule set against the checked-in regression set; they are not a claim of
universal performance against every real network or attacker behavior.

| Policy | Accuracy | Precision | Recall | F1 |
| --- | ---: | ---: | ---: | ---: |
| Low noise | 84.6% | 91.7% | 78.6% | 84.6% |
| Balanced | 96.2% | 93.3% | 100.0% | 96.6% |
| High coverage | 84.6% | 77.8% | 100.0% | 87.5% |

## Automatic removal

Listener signals are removed when the matching protocol, address, port and PID disappear. Other signals
are removed when their port is no longer active.

## Application identity

Application identity is resolved in this order:

1. Normalized process name with common and platform-specific aliases.
2. Known software-family patterns.
3. Cleaned product metadata.
4. File description.
5. Normalized process name with low confidence.

Normalization removes executable paths, `.exe`/`.AppImage` suffixes and common helper suffixes.
Versioned runtimes such as `python3.11` are matched by software family. Product and file-description
fallbacks reject generic operating-system labels and remove common trademark/version noise.
