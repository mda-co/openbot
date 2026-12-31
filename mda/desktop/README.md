# MDA & Co OpenBot desktop builds

This directory patches the official OpenBot desktop releases instead of
rebuilding OpenBot from source:

- Linux: official `x86_64` AppImage → repacked with `AppRun` defaults and seeds.
- Windows: official `x64` NSIS installer → extracted, updater metadata removed,
  packaged with an MDA launcher and a new NSIS installer.
- macOS: official arm64/x64 zip → wrapper defaults/seeds added, updater
  metadata removed, ad-hoc re-signed, packaged as a zip with an installer
  command.

All builds set `OPENBOT_AUTH_API_URL=https://auth.bots.mdancompany.com` and
`OPENBOT_REMOTE_SIGNAL_URL=wss://bots.mdancompany.com/v1/signal`, seed the
OpenBot server, voice, language, and setup defaults on first launch, and
remove `resources/app-update.yml` so electron-updater never runs. The update
preference seed also disables automatic and remote updates.

No secrets, tokens, or private keys are in this directory. The server ID,
public key, fingerprint, and service URLs are public defaults.

## Build with GitHub Actions

`.github/workflows/mda-desktop.yml` runs on the public fork and builds all
platforms on GitHub-hosted runners:

- Push to branch `mda` touching `mda/desktop/**` or the workflow builds Linux
  and Windows artifacts and creates/updates release tag `mda-v<version>` with
  those assets plus `manifest.json`.
- Manual run:
  - Actions → **MDA desktop builds** → **Run workflow**
  - Optional version input (blank reads `mda/desktop/version`)
  - `publish=true` creates/updates the release; set `publish=false` for a
    build-only run.
- macOS is a separate **MDA desktop macOS build** workflow because GitHub's
  hosted macOS runners can be capacity-constrained and should not block the
  Linux/Windows release or fail their workflow. Its artifacts can be attached
  separately once a build succeeds.

`mda/desktop/version` should match the server pin in the private infra repo.
Upgrade flow: update the server pin and deploy the server/account plane first,
then bump `mda/desktop/version` here and merge it to `mda`; the push publishes
the new desktop release.

## Local builds

```bash
# Linux
mda/desktop/build-linux.sh --version 0.98.0 --out /tmp/out

# Windows (PowerShell on Windows runner/desktop; requires 7-Zip, NSIS, python, csc)
mda/desktop/build-windows.ps1 -Version 0.98.0 -OutDir C:\temp\out

# macOS (requires macOS for ditto/codesign)
mda/desktop/build-macos.sh --version 0.98.0 --arch arm64 --out /tmp/out
mda/desktop/build-macos.sh --version 0.98.0 --arch x64 --out /tmp/out
```

## Notes

- Windows installers are unsigned; SmartScreen warns until we add a code
  signing certificate. macOS builds are ad-hoc signed; Gatekeeper needs the
  included install command (or removing quarantine) until we have an Apple
  Developer ID and notarization.
- Upstream releases use `OpenBot-<version>-<arch>.zip` for macOS (both x64 and
  arm64); Windows is the NSIS `.exe`; Linux is the `.AppImage`.
- The upstream checksum files are verified before patching.
