# cap

A tiny macOS command-line webcam viewer, built directly on AVFoundation/Cocoa.
No app bundle, no dependencies beyond the system frameworks — compile one
Swift file and run it. It opens a floating preview window for any video
capture device (built-in camera, Continuity Camera, Desk View camera, or a
USB/external webcam), and can optionally record the live stream to disk.
(Vibecoded, for what it's worth.)

`capapp` in this repo is the non-CLI counterpart: the same idea as a regular
menu-driven macOS app bundle (`Cap.app`) instead of a command-line tool, kept
in sync with `cap`'s features. `cap` is the CLI tool and is what's described
immediately below; `capapp` is documented in its own section further down.

## Build

```
cd cap && sh build.sh
```

Builds a universal (arm64 + x86_64) `cap` binary in place. For a quick
single-arch build during development, `swiftc -O cap/cap.swift -o cap/cap`
still works.

## Usage

```
cap [--full] [--query] [device:format | device name substring]
```

| Switch | Effect |
|---|---|
| (no args) | Opens the first discovered device at its recommended format, half resolution |
| `device name substring` | Pick a device whose name contains this string |
| `device:format` | Pick a numbered device + format from `--query`'s output, e.g. `1:2` |
| `--full` | Show the preview window at the capture device's full resolution (default: half) |
| `--query` | List every discoverable device and its available formats (numbered), then exit — no window, no permission prompt |
| `--help`, `-h` | Print usage and exit |

Example: run `cap --query` to see devices and formats, then `cap 1:2` to open
device 1 at its second-listed format.

## Hotkeys (while the preview window is focused)

| Key | Effect |
|---|---|
| `h` | Toggle an on-screen hotkey/usage overlay |
| `s` | Toggle recording the live stream to disk as `capture-<timestamp>.mp4` in the current directory |
| `f` | Toggle fullscreen |
| `t` | Toggle always-on-top |
| `Escape` | Quit (outside fullscreen, where it's reserved for exiting fullscreen) |
| `Cmd+Q` | Quit |

## Version history

Each iteration is preserved as its own commit (`cap v0` … `cap v09`) rather
than squashed, so `git log -- cap/` shows how the tool grew. The
[GitHub releases](../../releases) start at v08, the first public release.

<details>
<summary>Show all versions</summary>

- **v0** — initial preview window for external devices
- **v02** — `--full`/`--help` flags, device-name substring filter, stderr error logging
- **v03** — in-window hotkey/usage overlay (`h`)
- **v04** — support for built-in/Continuity/Desk View cameras, format-change verification, warning logging
- **v05** — recommended-format lookup
- **v06** — `--query`: numbered device/format listing, consistently sorted by resolution then fps
- **v07** — `device:format` numbered selection, timestamped MP4 recording (`s`)
- **v08** — first public release; no functional changes to `cap` itself (fixes the `Cap.app` bundle identifier, confirms no personal/machine-specific data anywhere in source or binaries)
- **v09** — `cap` is now built as a universal (arm64 + x86_64) binary via the new `cap/build.sh`, matching `capapp`; the previously released `cap` binary was arm64-only and wouldn't run on Intel Macs. No functional changes to `cap.swift` itself.

The compiled binary and source for the current version are attached to the
[latest GitHub release](../../releases/latest).

</details>

## capapp (GUI)

`capapp` is a regular signed macOS app bundle — no terminal, no flags. It
shows the same floating preview window as `cap`, controlled entirely through
its menu bar.

### Build

```
cd capapp && sh build.sh
```

Builds a universal (arm64 + x86_64) `Cap.app`, ad-hoc signed by default
(set `SIGN="Developer ID Application: NAME (TEAMID)"` to sign for
distribution instead), and packages it into `Cap.dmg` — a standard
drag-`Cap.app`-onto-Applications installer.

### Menus

| Menu | Item | Effect |
|---|---|---|
| Cap | Quit (`Cmd+Q`) | Quit |
| Device | *(device list)* | Pick which camera to preview (built-in, Continuity Camera, Desk View, or external) |
| View | Fullscreen (`Cmd+F`) | Toggle fullscreen |
| View | Always on Top (`Cmd+T`) | Toggle floating above other windows |
| View | Full Resolution (`Cmd+U`) | Toggle preview window between half and full device resolution |
| Capture | Record (`Cmd+R`) | Toggle recording the live stream to an MP4 in the app's Documents folder |

The last-selected device is remembered across launches. Unlike `cap`,
`capapp` is sandboxed, so its recordings are saved inside the app's own
container rather than an arbitrary working directory.

`Cap.dmg` is attached to the [latest GitHub release](../../releases/latest)
alongside the `cap` CLI tool — download it, open it, and drag `Cap.app` onto
the `Applications` shortcut inside.

### Gatekeeper

`Cap.app` is only ad-hoc signed, not notarized (notarization requires a paid
Apple Developer Program membership), so macOS will flag it as being from an
unidentified developer after downloading. To open it anyway:

- System Settings → Privacy & Security → scroll down and click **Open Anyway**
  next to the Cap warning, or
- in Terminal: `xattr -d com.apple.quarantine /Applications/Cap.app`
