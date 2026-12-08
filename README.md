**English** · [Русский](README.ru.md)

# Retinize

Retinize is a macOS menu bar app that turns HiDPI ("Retina") scaling on and off for an external monitor with one click. Sub-4K monitors such as 2560×1440 panels get crisp 2× text, the same way a MacBook's own screen does. No Dock icon.

Requires **macOS 27 or later** on **Apple Silicon**.

## How it works

macOS reads per-model display overrides from `/Library/Displays/Contents/Resources/Overrides` at startup. An override with a `scale-resolutions` list makes macOS offer extra HiDPI "looks like" sizes for that monitor, on Apple Silicon too. In each HiDPI mode macOS renders at 2× and the display hardware scales the image to the panel.

Retinize installs such an override once (administrator password, then a restart). After that, a click only switches the display mode: no virtual display, no mirroring. The monitor stays an ordinary extended display: any display can be the main one, Spaces swipes work on it, and its windows come back after replugging.

macOS also has HiDPI modes it hides, see [Hidden modes](#hidden-modes). On M1 and M2 one of them is the only way to get looks like 2560×1440 at 2× on a 1440p monitor, with or without the override.

## Installation

Get it in one of two ways:

- **Download from Releases** — open the [Releases](../../releases/latest) page of this repository and download `Retinize-<version>.zip` from the latest release.
- **Build it yourself** — see [Building from source](#building-from-source).

Move `Retinize.app` to `/Applications` and open it.

An ad-hoc signed app downloaded from the internet is blocked by Gatekeeper on first launch. Either allow it in System Settings → Privacy & Security → Open Anyway, or run:

```bash
xattr -dr com.apple.quarantine /Applications/Retinize.app
```

If another HiDPI tool (e.g. BetterDisplay) handles this monitor, turn its HiDPI or virtual screen off for it first.

## First run

1. Connect the monitor and click the Retinize icon. If macOS has a [hidden mode](#hidden-modes) for the monitor's own size at 2×, HiDPI turns on right away; the override is then only needed for the sizes in between (**Install HiDPI Override…** in the menu).
2. Otherwise Retinize offers to install the override for this monitor model and lists the sizes it will add. Click **Install…** and enter your administrator password.
3. Restart the Mac. macOS reads overrides only at startup.
4. Click the icon again: HiDPI is on.

If an override for this model already exists (BetterDisplay or a similar tool may have written it), Retinize keeps a copy in `~/Library/Application Support/Retinize/Backups` and puts it back when you remove Retinize's override.

## Usage

**Left click** the icon to toggle HiDPI:

- **On** — the chosen "looks like" size at 2×. Until you choose one, it's the panel's own size (e.g. looks like 2560×1440, rendered at 5120×2880): the same UI size as without HiDPI, but much sharper.
- **Off** — the panel's native resolution at 1×.

Both use the highest refresh rate the monitor offers for that mode. The icon shows the state: a TV with sparkles when HiDPI is on, a plain TV when it's off, dimmed when the remembered monitor isn't connected.

**Right click** (or Control-/Option-click) opens the menu:

- The monitor's name and state, with the "looks like" size and the resolution macOS really renders at, e.g. `Mi Monitor: HiDPI on, looks like 2304×1296, rendered at 4608×2592` or `Mi Monitor: HiDPI off, rendered at 2560×1440`
- **Turn HiDPI On / Off**
- **Size** — the HiDPI sizes macOS offers for the monitor, each with its render resolution, e.g. `Looks like 2304×1296, rendered at 4608×2592`. Picking one switches to it right away and remembers it for the next toggle.
- **Display** — which external monitor Retinize controls. With a single external monitor it's picked automatically.
- **Install / Reinstall / Remove HiDPI Override…** — `Override installed: restart to use it` appears until the Mac restarts after an install.
- **Launch at Login**
- **About** — the version, build number and copyright
- **Quit** (⌘Q)

## Hidden modes

For mirroring, macOS adds its own HiDPI modes to every monitor (on a 1440p monitor: looks like 2560×1440, 1600×1200, 1344×1008, 1280×960 and a few more), marks them "valid for mirroring" only and leaves them out of the mode list that apps and System Settings get, although the monitor runs them fine. Retinize reads the full list with the private CGS API, as BetterDisplay and [displayplacer](https://github.com/jakehilborn/displayplacer) do, adds the ones of the monitor's shape to **Size** and switches to them like to any other: instantly, no virtual display, no mirroring.

On M1 and M2 this matters for looks like 2560×1440 rendered at 5120×2880: macOS drops it from the override, so the hidden mode is the only way to get it.

What to keep in mind:

- **Private API.** Listing and switching to hidden modes uses `CGSGetDisplayModeDescriptionOfLength` and `CGSConfigureDisplayMode`, which Apple doesn't document. They have worked unchanged for over ten years, but a macOS update could change them.
- **System Settings can't tell it apart.** System Settings → Displays lists sizes by "looks like" only, so with the hidden mode on it highlights `2560 × 1440 (Default)`, the same entry as plain 1×. Whether HiDPI is on is seen in the Retinize menu (`rendered at 5120×2880`) or in `system_profiler SPDisplaysDataType`.

## Remembering the state

Retinize remembers the monitor by its vendor, product and serial number, and its HiDPI state and size. It puts that state back when the monitor is reconnected, after the Mac wakes up and when Retinize starts. A resolution changed elsewhere (e.g. in System Settings) is remembered too.

## Sizes in the override

The override gets the panel's own size and smaller sizes of the same shape down to half of it, plus the built-in display's "looks like" size. For a 2560×1440 monitor: 2560×1440, 2304×1296, 2048×1152, 1920×1080, 1680×945, 1600×900, 1440×810, 1280×720, and 1440×900 on a 13" MacBook Air. macOS can still decline an individual size; it then isn't listed under **Size**. On M1 and M2 macOS drops 2560×1440 (5120×2880) from the override; Retinize uses macOS's own [hidden mode](#hidden-modes) of that size instead.

The override applies to every monitor of the same model. Changing the list means reinstalling the override (password and restart again).

## Launch at Login

**Launch at Login** uses the system mechanism (`SMAppService`). It is tied to the app's location, so move Retinize to `/Applications` first. If macOS asks for approval, the menu item points to System Settings.

## Uninstalling

Choose **Remove HiDPI Override…** in the menu (it turns HiDPI off first), restart the Mac, then delete `/Applications/Retinize.app`. Its preferences:

```bash
defaults delete com.theres1stance.retinize
```

Retinize leaves WindowServer's `DisplayResolutionEnabled` setting, which it turns on at install, alone.

## Building from source

Only the Xcode Command Line Tools are needed — full Xcode is not required. There are no other dependencies: only system frameworks (AppKit, CoreGraphics, ServiceManagement). The private CGS calls for [hidden modes](#hidden-modes) are declared in `Retinize/PrivateAPI.h`, which `build.sh` passes to `swiftc`.

```bash
xcode-select --install   # once
./build.sh               # build into build/
./build.sh --test        # run the tests, then build
./build.sh --install     # build and install into /Applications
```

The script compiles with `swiftc` (Swift 6), assembles `build/Retinize.app` (arm64, macOS 27+), renders the icon, stamps the build number (build time in UTC, `yyyyMMddHHmm`), signs it ad-hoc (no Apple Developer account needed) and packs it into `build/Retinize-<version>.zip`. With `--install` it also copies the app to `/Applications/Retinize.app`, replacing the previous version.

The tests cover everything that doesn't need a real monitor: the size list, the override file, the scripts that install it, mode selection, the toggle and restore logic, and the stored settings. XCTest comes only with full Xcode, so `Tests/` has its own small runner.

If it reports that the SDK is too old, update the Command Line Tools in System Settings → General → Software Update.

## Credits

- [machidpi](https://github.com/ac50/machidpi) — the override format that works on Apple Silicon.
- [BetterDisplay](https://github.com/waydabber/BetterDisplay) — switching to hidden HiDPI modes.
- [displayplacer](https://github.com/jakehilborn/displayplacer) — the CGS display mode calls.
- [one-key-hidpi](https://github.com/xzhih/one-key-hidpi) — the original override approach.

## License

[MIT](LICENSE)
