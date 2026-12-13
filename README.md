# Night Worker

macOS menu bar app for people who leave their Mac running overnight: one panel to keep the Mac awake, dim the main display, switch off external displays, quit unneeded apps and put the Mac to sleep when the job is done. Scriptable from the command line.

Status: planning. Inspired by the ideas of [MonitorControl](https://github.com/MonitorControl/MonitorControl) and [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) (no code copied).

## Free edition (this repo, MIT)
- Active / Inactive mode: toggle from the menu bar, a global hotkey or the CLI; detects keep-awake state automatically
- Per-display brightness, in both modes
- On Active: turn off external displays, dim the main display, quit apps from a simple list
- Sleep from the menu or CLI (stops keep-awake first)
- Quick panel in the menu bar; advanced settings in a separate window
- CLI: `nightworker on | off | status | sleep`

## Pro edition (paid, separate closed-source module)
Schedules and auto Active at set hours, profiles, rules for quitting apps (by condition), "job finished" detection then auto-sleep, notifications, power and electricity report.

## Upgrading from the free app
The free app has an **Upgrade to Pro** button (opens the purchase page) and an **Activate** field. After purchase you paste your license key; the app checks it offline (signed key) and enables the Pro module without reinstalling. Design: [docs/EDITIONS.md](docs/EDITIONS.md).

## License
MIT, free and open source. See [LICENSE](LICENSE). The Pro module is not part of this repo.
