# Forge

This repo is public: tests, fixtures, sample data, docs and comments must be generic, with no personal data (real names, personal media or reading lists, calendars, health, money, machine names).
- Before calling a change done, run `scripts/check` (format, lint, every test suite; CI runs the same script). `scripts/check --fast` is format and lint only; `swiftformat .` fixes formatting. Lint and format rules: `.swiftlint.yml`, `.swiftformat`.
- Before writing or changing UI, read SharedUI's `AGENTS.md` (the `shared-ui` package the UI depends on): colors, type, spacing, radii and common components come from it. `scripts/check` runs its lint over all UI code (`lint/shared-ui`, a synced copy: don't edit it; suppressions need a reason in `lint/suppressions.allow`).
- Installing the iPhone app on a device:

  ```bash
  cd App && xcodebuild -project Forge.xcodeproj -scheme ForgeiOS -configuration Release -destination 'generic/platform=iOS' -derivedDataPath ../build-device.noindex build
  xcrun devicectl device install app --device <iphone-id> ../build-device.noindex/Build/Products/Release-iphoneos/Forge.app
  ```
- Build, test and hub setup: `README.md` and `docs/hub.md`.
- Machine-specific and personal details (device ids, hosts, deploy habits) live in the gitignored `CLAUDE.local.md`.
