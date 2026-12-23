# True Charge

[![Latest release](https://img.shields.io/github/v/release/mriziq/true-charge)](https://github.com/mriziq/true-charge/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="docs/screenshots/hero.png" alt="True Charge dropdown open in the macOS menu bar on a clean desktop" width="900">
</p>

True Charge is a lightweight, native macOS menu bar app that shows how much usable battery charge you actually have relative to your battery's **original design capacity**, accounting for degradation. It is a small AppKit utility with no Dock icon, no network access, no analytics, no third-party dependencies, and no privileged helpers.

By default the menu bar shows **True Charge**, not the percentage macOS reports:

```
batteryHealth = 100 * maxCapacity / designCapacity
trueCharge    = 100 * currentCapacity / designCapacity
```

For example, with a design capacity of 6,000 mAh, a current full-charge capacity of 5,040 mAh (84% health), and 3,528 mAh remaining, the menu bar shows `59%` and the dropdown shows `58.8%`. System Charge is still available from the dropdown and can be selected as the menu bar display mode in Preferences.

True Charge is a design-capacity-relative estimate. It is **not** a runtime prediction, and it does **not** modify macOS's own state-of-charge measurement.

## Features

- Percentage and a crisp, native-style vector battery icon in the menu bar.
- Percentage font uses the system menu bar font; the icon is drawn as a vector image so it stays sharp at Retina and non-Retina scales.
- Normal state uses template rendering so the indicator follows light/dark appearance, menu bar selection highlighting, and accessibility contrast automatically.
- Yellow fill in Low Power Mode and red fill for critically low system charge (at or below 10%); charging adds a lightning bolt, and "connected but not charging" never looks actively charging.
- Clicking the menu bar item opens a native dropdown with:
  - Headline percentage for the selected display mode
  - Power source and charging state
  - System Charge, Battery Health, and True Charge, with explicit `(estimated)`, `(above design)`, and `(system fallback)` annotations where needed
  - A labeled segmented capacity bar (charged / available / degraded) and an above-design annotation when relevant
  - Design Capacity, Maximum Capacity, Remaining Charge, Cycle Count, Temperature, and Condition
  - `Battery Settings…`, `Preferences…`, and `Quit True Charge`
- Missing or invalid readings show `Unavailable` instead of fabricated values or zero placeholders.
- Retains the last valid snapshot on transient read failures and shows a stale-data notice in the dropdown until readings recover.
- Accessibility label on the menu bar item includes True Charge, System Charge, the displayed percentage, charging state, and stale state.
- Preferences: display mode (True Charge or System Charge), Show percentage (optional icon-only mode), and opt-in Launch at login.
- Refreshes on launch, wake, power-source changes, Low Power Mode changes, a 30-second fallback timer, and immediately when the menu opens. Bursts of notifications are coalesced and UI work happens on the main actor.

## Install

### Download the DMG

Download the latest release from the [Releases page](https://github.com/mriziq/true-charge/releases/latest):

1. Open the downloaded `TrueCharge-<version>.dmg`.
2. Drag **True Charge** into **Applications**.
3. Launch **True Charge** from Applications.

### If macOS says it cannot verify the app

Release builds are signed with a Developer ID Application certificate and the hardened runtime when one is available on the build machine, and the build script supports notarization. If you are using a build that has not been notarized yet (or a local source build signed ad-hoc), macOS Gatekeeper will show a warning. You can get past it in either of these ways:

- **Right-click → Open:** Right-click **True Charge** in Applications, choose **Open**, then confirm **Open** in the dialog. You only need to do this once.
- **Remove the quarantine flag** (if you trust where you downloaded it):

  ```bash
  xattr -dr com.apple.quarantine "/Applications/True Charge.app"
  ```

Notarization is what removes the warning for all users without any manual step. See [Building and distributing](#building-and-distributing) for the maintainer commands.

The app is built as a universal binary (`arm64` + `x86_64`) and requires macOS 13 or later.

### Hide the native battery indicator

macOS does not allow an app to replace or remove the built-in battery item. True Charge adds a separate status item. To avoid seeing two battery indicators, hide the native one manually:

1. Open **System Settings**.
2. Go to **Control Center** (on macOS 26, **Control Center → Battery**; wording varies slightly between macOS releases).
3. Set **Battery → Show in Menu Bar** to **Don't Show** / turn it off.

True Charge never changes system preferences for you. Menu bar item ordering is controlled by macOS and can be rearranged with ⌘-drag.

## Usage

- Click the menu bar item to open or close the telemetry dropdown.
- `Preferences…` opens a small native settings window:
  - **Display mode** — True Charge (default) or System Charge. The menu bar percentage and icon fill both follow this selection.
  - **Show percentage in menu bar** — enabled by default; turn it off for icon-only mode.
  - **Launch at login** — opt-in via `ServiceManagement` (`SMAppService.mainApp`); approval may be requested in System Settings → General → Login Items on first enable.
- `Battery Settings…` opens the macOS Battery settings pane in System Settings.
- Preferences are stored in `UserDefaults` under the app's bundle identifier.
- `Quit True Charge` terminates the app.

## Build from source

Requirements: Xcode with the macOS SDK (macOS 13+ deployment target; developed and tested with Xcode 26.6 / macOS 26.3.1).

```bash
git clone https://github.com/mriziq/true-charge.git
cd true-charge

# Run unit tests
xcodebuild -project TrueCharge.xcodeproj -scheme TrueCharge -configuration Debug -derivedDataPath build test

# Build a release app
xcodebuild -project TrueCharge.xcodeproj -scheme TrueCharge -configuration Release -derivedDataPath build build
open build/Build/Products/Release/TrueCharge.app
```

Or open `TrueCharge.xcodeproj` in Xcode and run the `TrueCharge` scheme.

To package a distributable DMG locally:

```bash
./scripts/build-dmg.sh
# → dist/TrueCharge-1.1.0.dmg
```

The Xcode project itself is ad-hoc signed (`CODE_SIGN_IDENTITY = "-"`) so it builds and runs without a developer account. The DMG script automatically re-signs the app with a **Developer ID Application** identity if one is present in the keychain, with the hardened runtime and a secure timestamp.

### Building and distributing

If you have a Developer ID Application certificate, `scripts/build-dmg.sh` signs the app and DMG automatically. To also notarize and staple them, store notary credentials once and pass the profile name:

```bash
xcrun notarytool store-credentials "true-charge" \
  --apple-id "you@example.com" \
  --team-id "YOURTEAMID" \
  --password "app-specific-password"

NOTARY_PROFILE=true-charge ./scripts/build-dmg.sh
```

Alternatively set `APPLE_ID`, `APP_SPECIFIC_PASSWORD`, and `APPLE_TEAM_ID` in the environment when running the script. The script notarizes and staples both the app and the DMG. Without credentials it still produces a Developer ID-signed (or ad-hoc, if no identity exists) DMG and prints the notarization instructions.

## Telemetry notes

True Charge reads battery data directly from IOKit on the main process without shelling out to commands such as `ioreg` or `system_profiler`.

- System percentage, power source, charging state, and condition come from the IOKit power-source APIs (`IOPSCopyPowerSourcesInfo`, `IOPSCopyPowerSourcesList`, `IOPSGetPowerSourceDescription`).
- Raw capacities, cycle count, and temperature come from the `AppleSmartBattery` IORegistry entry (`DesignCapacity`, `AppleRawMaxCapacity`, `AppleRawCurrentCapacity`, `CycleCount`, `Temperature`).
- Low Power Mode comes from `ProcessInfo.isLowPowerModeEnabled`.
- Change notifications come from `IOPSNotificationCreateRunLoopSource`, plus wake and power-state notifications.

### What was observed on the target Mac (macOS 26.3.1, Apple Silicon)

These keys are implementation-dependent and not a stable public telemetry contract. On the development machine running macOS 26.3.1, we verified:

- `MaxCapacity` and `CurrentCapacity` in the `AppleSmartBattery` registry are **normalized percentages** (for example `MaxCapacity = 100`, `CurrentCapacity = 63`), not mAh. True Charge ignores those registry keys and reads `AppleRawMaxCapacity` and `AppleRawCurrentCapacity` for raw mAh values.
- `DesignCapacity` is in mAh (6,075 on the development battery).
- `Temperature` is in tenths of a Kelvin (for example `3129` → 39.75 °C).
- `BatteryHealthCondition` / `BatteryHealth` from the IOKit power-source description provide labels such as `Check Battery` / `Poor`; `Condition` is never inferred from a health-percentage threshold.
- Values vary by battery, OS version, and hardware. The parsing and validation logic is covered by fixtures, including a fixture matching the key semantics observed above. No serial numbers or unrelated registry data are read or logged.

### Validation and fallbacks

- `batteryHealth = 100 * maxCapacity / designCapacity`
- `trueCharge = 100 * currentCapacity / designCapacity`
- If raw current capacity is unavailable, True Charge estimates `systemCharge * batteryHealth / 100` and labels the dropdown value `(estimated)`.
- If design capacity or health is unavailable/invalid, System Charge is shown only as an explicitly identified fallback (`(system fallback)` in the header, a matching note in the accessibility label, and `Unavailable` in the True Charge row). It is never silently presented as True Charge.
- Zero denominators, negative values, non-finite values, and inconsistent units are rejected. Raw capacities are sanity-checked against design capacity, each other, and the macOS state-of-charge reading so normalized percentages cannot be mistaken for mAh (and units are not inferred from magnitude alone).
- Above-design capacities are allowed; displayed percentage and icon fill are clamped to 0–100 while raw readings and an `(above design)` annotation remain visible in diagnostics.
- Menu bar percentage is rounded to the nearest integer; dropdown percentages use one decimal place (trailing zeros trimmed, e.g. `58.8%`, `84%`, `70%`). Number and unit formatting follow the current locale.
- On a Mac with no internal battery, the menu shows an unavailable state and battery-specific rows are disabled.

## Architecture

```text
TrueCharge/
  AppDelegate.swift            NSApplication setup, dependency wiring
  BatterySnapshot.swift        Snapshot, reading, provenance, and resolved-charge models
  BatteryProvider.swift        BatteryProvider protocol and error type
  IOKitBatteryProvider.swift   IOKit power-source + AppleSmartBattery reader and parser
  BatteryCalculator.swift      Pure validation, calculation, fallback, and segment logic
  BatteryMonitor.swift         Refresh scheduling, coalescing, notifications, stale retention
  StatusItemController.swift   NSStatusItem title, icon, appearance, accessibility
  BatteryIconRenderer.swift    Vector battery icon drawing
  BatteryMenuController.swift  Native NSMenu with telemetry row views and actions
  BatteryPresentation.swift    Locale-aware formatting, clamping, state/label text
  Preferences.swift            UserDefaults + ServiceManagement launch-at-login
  PreferencesView.swift        SwiftUI preferences window
TrueChargeTests/
  BatteryCalculatorTests.swift
  BatteryProviderTests.swift
  BatteryPresentationTests.swift
```

Acquisition, calculation, presentation, and settings are separated so UI and calculation logic can be tested with synthetic snapshots. The `BatteryProvider` protocol is injectable.

## Testing

The test suite covers 42 tests:

- The specification example (6,000 / 5,040 / 3,528 mAh / 70% → 84% health, 58.8% true charge, `59%` menu bar)
- 0% and 100% charge, degraded batteries, missing keys, zero design capacity, negative/non-finite values
- Rejection of percentage-valued registry fields masquerading as mAh
- Estimated fallback and explicit system-fallback behavior
- Above-design capacity handling and clamping
- macOS 26 key-semantics fixture and temperature conversion
- Formatting, critical-low threshold, charging state, accessibility labels, icon template/color state
- Menu row layout (including header percentage visibility)
- Preferences defaults and persistence
- Launch-at-login registration lifecycle via `SMAppService`
- A live IOKit provider smoke test (skips gracefully on machines without a battery)

Run them with:

```bash
xcodebuild -project TrueCharge.xcodeproj -scheme TrueCharge -configuration Debug -derivedDataPath build test
```

## Verified vs. untested

**Verified during development on the target Mac:**

- Release app builds and launches as a standalone `.app` on macOS 26.3.1 (Apple Silicon), with no Dock icon.
- App icon is bundled in `AppIcon.icns` and wired through `CFBundleIconFile`.
- The README hero screenshot was captured from the running release app with its dropdown open on a clean desktop.
- Real hardware telemetry reads correctly (design capacity, raw max/current capacity, system percentage, cycle count, temperature, condition, Low Power Mode, charging state).
- Menu bar item, dropdown, Battery Settings action, Preferences window, display-mode switching, icon-only mode, Quit action, and preference persistence across relaunch were exercised.
- 42 unit tests pass, including the live IOKit provider check on the development Mac.

**Not fully verified / limitations:**

- Visual side-by-side parity with the native indicator was not pixel-verified; the icon is a custom vector approximation using system metrics and colors.
- Built as a universal binary, but only `arm64` on macOS 26.3.1 was tested.
- Physical plug/unplug transitions and wake-from-sleep refreshes were not exercised end-to-end; the notification paths are implemented and unit-tested pieces are covered separately.
- Launch-at-login registration/unregistration was verified through the test host; a full logout/login cycle was not tested.
- Above-design capacity was tested with fixtures only (no such battery was available).
- A Mac without an internal battery was simulated with fixtures only.
- Notarization requires Apple notary credentials (`notarytool` keychain profile or App Store Connect API key). The build script supports it, but the released DMG may still be unnotarized if no credentials were supplied; Gatekeeper will then require a manual Open confirmation or removing the quarantine flag.

## License

[MIT](LICENSE)
