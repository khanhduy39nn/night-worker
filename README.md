# Night Worker

macOS menu bar app for people who leave their Mac running overnight. One panel to keep the Mac awake, dim the main display, switch off external displays, quit unneeded apps and put the Mac to sleep when the job is done. Scriptable from the command line.

Inspired by the ideas of [MonitorControl](https://github.com/MonitorControl/MonitorControl) and [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) (no code copied). Needs macOS 13 or later; external display control needs an Apple Silicon Mac.

## What it does
- Optional in Active mode: mute the sound, switch Bluetooth off
- **Active / Inactive mode** from the menu bar switch, a global shortcut (default ⌃⌥⌘N) or, with Pro, the CLI
- **Detects automatically**: turns Active on when KeepingYouAwake or Amphetamine keeps the Mac awake (list is editable)
- **In Active mode**: keeps the Mac awake (no idle sleep, display stays on so no screen lock, like KeepingYouAwake), turns external displays off, dims the built-in display, quits the apps you listed, and can switch Bluetooth off (optional). Everything is put back when Active ends
- **Brightness per display** in the panel, remembered separately for Active and Inactive
- **Sleep now**: leaves Active mode, then puts the Mac to sleep
- Settings window for the rest: shortcut, open at login, how displays are switched off, app list

## Install (from source)
Needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/khanhduy39nn/night-worker.git
cd night-worker
scripts/install.sh
```

This builds `Night Worker.app`, copies it to `/Applications` and links the `nightworker` command into `~/.local/bin`.

## Command line
```
nightworker on | off | toggle        Switch Active mode (Pro)
nightworker status [--json]          Show mode and displays
nightworker sleep                    Leave Active mode, then put the Mac to sleep
nightworker brightness <target> <0-100>
nightworker display <target> on|off  Switch an external display
nightworker displays                 List displays (works without the app)
nightworker quit                     Quit the app
```
`<target>` is `all`, `builtin`, `external`, a number from `status`, or part of a display name. The app is started if it is not running. A script or an AI agent can end a long job with `nightworker sleep`.

## Good to know
- Switching external displays off has three ways (Settings > Displays): disconnect from the Mac (default), monitor standby over DDC, or brightness 0. If one does not work on your monitor the next is tried. If a display ever stays off, quit Night Worker or re-plug the cable.
- With several external monitors, brightness is matched to monitors by order and can pick the wrong one.
- Brightness control uses private macOS interfaces, so the app cannot go on the Mac App Store.

## Development
```bash
swift build                 # debug build
swift run nwselftest        # checks that need no display
scripts/build-app.sh        # build/Night Worker.app
```
`NIGHTWORKER_HOME=<folder>` makes the app and CLI use another data folder (default `~/Library/Application Support/NightWorker`).

Code: `Sources/NightWorkerCore` (displays, power, license, controller), `Sources/NightWorkerUI` (menu bar panel, settings, shortcut), `Sources/nightworker` (CLI).

## Pro edition
Night Worker Pro is a paid build of the same app with automation on top: a daily schedule for Active mode, "watch a job, then sleep the Mac when it ends" (also `nightworker pro watch <process>`), reopening the apps Active closed, a screen saver that never locks the Mac, switching Active from the command line, and keeping the brightness you set while Active for the next Active. Buy a license key, paste it in Settings > Pro, and install the Pro build. Details: [docs/EDITIONS.md](docs/EDITIONS.md).

## License
MIT, free and open source. See [LICENSE](LICENSE). The Pro features are not part of this repo.
