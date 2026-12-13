# Free and Pro editions

## Principle
This repo is the complete free app, MIT licensed. Pro is a second build of the same app: a private repo that depends on this package and adds closed-source features through a small plugin interface.

## How upgrade works
1. Free app: **Get Pro** (panel and Settings > Pro) opens the sales page.
2. After payment the buyer gets a license key (`NW1.<data>.<signature>`).
3. The buyer pastes the key in Settings > Pro. The app checks the Ed25519 signature against the public key built into it. No server and no network are needed.
4. With a valid key the free app shows a download link for the Pro build. The Pro build reads the same settings, so the key is already there and Pro features switch on.
5. Removing the key switches Pro features off; everything free keeps working.

## Plugin interface
`NightWorkerPlugin` (in `NightWorkerUI`): a plugin can add a block to the menu bar panel, a tab to Settings, and CLI commands (`NightWorkerController.commandHandlers`). The Pro app is just `NightWorkerMain.run(plugins: [ProPlugin()])`.

## Why two builds, not a download-on-activate module
Loading closed code into a running app needs matching code signatures and breaks easily between versions. Two builds from one core is the simple, common way.

## Honest limits
The free code is open, so anyone can remove the license check in a fork. Pro value is in the closed features, updates and support, not in hiding the check.

## Not done yet
- A sales page and payment (Paddle, LemonSqueezy or Gumroad), and sending keys automatically after payment.
- Developer ID signing and notarization, needed before other people can open a downloaded build without warnings.
