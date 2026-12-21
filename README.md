<p align="center">
  <img src="Resources/AppIcon.png" width="160" alt="Guarana app icon">
</p>

<h1 align="center">Guarana</h1>

<p align="center">
  <a href="https://github.com/manorajesh/guarana/actions/workflows/build.yml"><img src="https://github.com/manorajesh/guarana/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/manorajesh/guarana/releases/latest"><img src="https://img.shields.io/github/v/release/manorajesh/guarana?sort=semver" alt="Latest release"></a>
  <a href="https://github.com/manorajesh/guarana/releases"><img src="https://img.shields.io/github/downloads/manorajesh/guarana/total" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-AppKit-F05138?logo=swift&logoColor=white" alt="Swift">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/manorajesh/guarana" alt="License"></a>
</p>

<p align="center">A tiny macOS menu bar app for toggling <code>caffeinate</code>.</p>

Click the guarana icon to keep the Mac awake; click it again to let it sleep. The berry is outlined while Guarana is off and filled while it is on.

Right-click or Control-click the menu bar icon for uptime, `Keep Display On`, `Stay Awake with Lid Closed`, `Turn On` / `Turn Off`, `About Guarana`, and `Quit`.

`Keep Display On` is enabled by default. When disabled, Guarana still keeps the Mac awake from idle sleep, but it does not pass `-d` to force the display to stay on.

### Stay Awake with Lid Closed

`caffeinate` can't stop a MacBook sleeping when its lid closes. With `Stay Awake with Lid Closed` checked, Guarana also switches off lid-close sleep for as long as it is on, and the seed of the menu bar icon turns red to show it.

- It follows the main toggle. Turning Guarana off, or quitting it, restores normal lid sleep straight away. The checkbox itself is remembered, like `Keep Display On`, so the next time you turn Guarana on it applies again.
- It needs no password or administrator rights. Do remember it's on, though: a Mac that stays awake in a closed bag gets hot and drains its battery.
- Choosing Sleep from the Apple menu still works, and so does the forced sleep on a nearly empty battery.
- The option is hidden on Macs without a lid.

Under the hood this is the kernel's "clamshell sleep" switch, the same one macOS uses to keep a MacBook awake with its lid closed when an external display is attached. See [Process Cleanup](#process-cleanup) for how it is switched back.

### About

`About Guarana` opens the standard macOS About panel with the version and build number, lifetime stats, the commit and date it was built from, and a link to this repository. The stats are: longest awake session, total awake time, number of sessions, and the longest stretch with lid sleep switched off.

The stats count time the Mac was actually awake, so a night spent asleep with the lid closed doesn't inflate them. They never leave your Mac: they are stored with Guarana's other preferences and can be reset, along with the menu options, by quitting Guarana and running:

```sh
defaults delete dev.mano.guarana
```

## Install

Download `Guarana-<version>.zip` from the [latest release](https://github.com/manorajesh/guarana/releases/latest), unzip it, and move `Guarana.app` to `/Applications`. It is a universal binary (Apple silicon and Intel).

If the release isn't notarized, macOS will block the first launch. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**, or clear the quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/Guarana.app
```

## Build

Requirements:

- macOS 13 or later
- Xcode 16 or later, or the matching command line tools (Swift 6)

```sh
make
```

The app bundle is created at:

```text
build/Guarana.app
```

Run it with:

```sh
make run
```

To install it for regular use, copy the built app into `/Applications`:

```sh
cp -R build/Guarana.app /Applications/
```

Other targets:

- `make test` runs the unit tests (`swift test`). They start and stop the real `caffeinate`, but never touch the lid sleep setting.
- `make dist` signs the app (ad-hoc by default, or `CODESIGN_IDENTITY="Developer ID Application: …"`) and zips it to `build/Guarana.zip`.
- `make icon` regenerates `Resources/AppIcon.icns` and `Resources/AppIcon.png` from `scripts/generate-icon.swift`, which draws the same guarana berry as the menu bar icon (both take its shape from `Sources/Guarana/GuaranaGlyph.swift`).

## Releases

Pushing a version tag (for example `git tag v2.0 && git push origin v2.0`) runs the [Build workflow](.github/workflows/build.yml), which tests and builds a universal app, stamps the version from the tag, and publishes the zip to GitHub Releases. Tags must look like `v2`, `v2.0` or `v2.0.1`.

Every push and pull request is tested and built with a read-only token. Only the tag-triggered release job can publish, and it is the only one that sees the signing secrets.

Signing and notarization run automatically when these repository secrets are set; without them the release is ad-hoc signed:

| Secret | Value |
| --- | --- |
| `MACOS_CERTIFICATE` | Base64-encoded Developer ID Application `.p12` (`base64 -i cert.p12 \| pbcopy`) |
| `MACOS_CERTIFICATE_PASSWORD` | Password for the `.p12` |
| `APPLE_ID` | Apple ID email of the developer account |
| `APPLE_TEAM_ID` | 10-character team ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password from account.apple.com |

## Process Cleanup

When enabled, the app runs:

```sh
/usr/bin/caffeinate -i -d -w <app-pid>
```

If `Keep Display On` is unchecked, it leaves out `-d`:

```sh
/usr/bin/caffeinate -i -w <app-pid>
```

The `-w` option makes `caffeinate` release its assertions and exit when the app process exits. The app also terminates its child process when toggled off, when quitting normally, and when receiving `SIGINT`, `SIGTERM`, or `SIGHUP`.

Lid-close sleep works differently: it is a switch in the kernel, and the kernel does not switch it back when the process that flipped it goes away. So while `Stay Awake with Lid Closed` is in effect, Guarana runs a second copy of itself as a small guard:

```sh
Guarana.app/Contents/MacOS/Guarana --lid-guard <app-pid>
```

The guard has no UI. It holds the switch, re-asserts it every 30 seconds in case the system changed it, and restores lid sleep when Guarana stops it or when the app process exits for any reason, including a crash or a force quit. If the guard itself is killed, Guarana restores lid sleep and turns itself off. The switch does not survive a restart.

## Why Guarana?

I like the drink Guaraná Antarctica. The guarana berry is native to the Amazon basin and contains caffeine, keeping you (and the Mac) awake. The app's icon is a stylized guarana berry from [Lívia Zambolim](https://www.behance.net/gallery/108504977/Redesign-de-logo-Guarana-Antarctica?tracking_source=search_projects_recommended%7Cguarana).