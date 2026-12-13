# Free and Pro editions

## Principle
This repo is the complete free app. Pro is a separate closed-source bundle that plugs into it. Nothing Pro-specific lives here except the plugin interface and the license check.

## How upgrade works
1. Free app: **Upgrade to Pro** opens the sales page (payment handled by a merchant-of-record service such as Paddle or LemonSqueezy).
2. After payment the buyer gets a license key.
3. Free app: **Activate** takes the key and verifies its Ed25519 signature offline against a public key embedded in the app. No server is needed to run.
4. The app downloads the Pro bundle (signed, from the sales/download host), verifies it, and loads it as a plugin. Pro features appear in the same panel.
5. Deactivate removes the key and unloads the bundle; the free app keeps working.

## Plugin interface (to be defined in code)
Pro registers: extra menu panel sections, extra settings pages, extra CLI subcommands, and background tasks (schedules, job watcher). The free app exposes a small `ProPlugin` protocol and a feature flag set.

## Honest limits
The free code is open, so anyone can bypass the check in a fork. Pro value is in the closed bundle, updates and support, not in hiding the check.

## Open questions
- Plugin loading under App Sandbox / hardened runtime: likely needs distribution outside the Mac App Store and a Developer ID signature.
- Fallback if dynamic loading is too painful: ship two builds (Free, Pro) from the same core.
