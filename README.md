# Dashboard

A private iPhone dashboard for a home server: what needs attention, media, servers, agents and health.
Read-only. SwiftUI, iOS 17+, no third-party code.

The app talks to a small home service that is not part of this repo. Each phone is paired once with a one-time
code and keeps its own token in the Keychain. Plain http is only accepted for addresses on the home network.

- `GlanceKit/`: models and formatting, tested on Linux and macOS (`swift test --package-path GlanceKit`)
- `App/`: the app. `-demo` runs it on made-up data from `App/Resources`
- `project.yml`: XcodeGen spec (`xcodegen generate`)
- `.github/workflows/ios.yml`: tests, screenshots and TestFlight upload

Never commit real data, addresses or keys: this repo is public.
