# Application Identity

Port Atlas resolves a process to a user-facing application name in five stages.

The checked-in catalog contains hundreds of exact executable aliases plus software-family patterns
covering common Windows, Linux and macOS applications.

## Resolution order

1. **Normalize the executable name**
   - Remove directory components and surrounding quotes.
   - Convert to lowercase for matching.
   - Remove extensions such as `.exe` and `.AppImage`.
   - Remove configured helper/service suffixes.

2. **Exact aliases**
   - Check `common`.
   - Check the current platform section: `windows`, `linux` or `macos`.
   - Exact aliases have high confidence.

3. **Software families**
   - Match process, product or file-description text against `softwareFamilies`.
   - Families handle versioned or vendor-specific executables such as `python3.11`,
     `electron-helper` or Chromium-based browser processes.

4. **Product and file metadata**
   - Use cleaned product metadata when available.
   - Fall back to the file description.
   - Product and description matches have medium confidence.

5. **Technical process name**
   - Preserve the original process-name casing when possible.
   - Add the company name for short technical names.
   - This fallback has low confidence and is treated as less trustworthy by signal rules.

The signal engine receives both the display name and its source/confidence. Low-confidence names are
treated as more uncertain; they are not considered equivalent to an exact alias.

## Editing exact aliases

Edit `config/app-aliases.json` and find the `common` section or the relevant platform section.

```json
{
  "common": {
    "myapp": "My Application"
  },
  "windows": {
    "myapp-service": "My Application Service"
  }
}
```

Keys are normalized executable names without `.exe`. Values are the names shown in the UI.
Exact aliases should be preferred when the executable name is stable.

## Editing software families

Use `softwareFamilies` when multiple executables belong to the same product or when the process name
contains a version or helper suffix.

```json
{
  "patterns": ["myproduct", "my-product"],
  "name": "My Product"
}
```

Order matters. Put specific patterns before broad patterns. For example, place
`microsoft edge webview2` before `microsoft edge`.

Patterns are matched case-insensitively as literal substrings against:

- normalized process name,
- cleaned product name,
- cleaned file description.

Keep patterns specific enough to avoid matching unrelated software.

## Catalog sources

The Windows catalog uses public executable names from
[ScoopInstaller/Main](https://github.com/ScoopInstaller/Main) as discovery candidates. Entries are
filtered, normalized, deduplicated and assigned user-facing names before inclusion. Cross-platform
aliases and software families are maintained locally to avoid importing package-manager noise.

## Editing normalization

The `normalization` section controls executable cleanup:

```json
{
  "stripExtensions": [".exe", ".appimage"],
  "helperSuffixes": [" helper", "-helper", "_helper", " service", "-service", "-svc"]
}
```

Add suffixes only when removing them still identifies the same product. Over-broad suffix removal can
merge unrelated applications.

## Validation

After editing, run:

```powershell
pwsh -NoProfile -File tests/static-checks.ps1
pwsh -NoProfile -File tests/run-tests.ps1
```

Restart the local service so it reloads configuration:

```powershell
pwsh -NoProfile -File scripts/control.ps1 -Action stop
pwsh -NoProfile -File scripts/control.ps1 -Action start
```

Check a running result in the dashboard port dialog or through a local snapshot. Each process detail
includes `Application`, `IdentitySource`, `IdentityConfidence`, `CompanyName` and `ExecutablePath`.
