<p align="center">
  <img src="docs/app-icon.png" alt="True Charge app icon" width="128" height="128">
</p>

<h1 align="center">True Charge</h1>

<p align="center">
  <a href="https://github.com/mriziq/true-charge/releases/latest"><img src="https://img.shields.io/github/v/release/mriziq/true-charge" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
</p>

<p align="center">
  <img src="docs/screenshots/hero.png" alt="True Charge dropdown open in the macOS menu bar on a clean desktop" width="900">
</p>

For those with battery trust issues. True Charge is a lightweight, native macOS menu bar app that shows how much usable battery charge you actually have relative to your battery's **original design capacity**, accounting for degradation. It is a small AppKit utility with no Dock icon, no network access, no analytics, no third-party dependencies, and no privileged helpers.

By default the menu bar shows **True Charge**, not the percentage macOS reports:

```
batteryHealth = 100 * maxCapacity / designCapacity
trueCharge    = 100 * currentCapacity / designCapacity
```

For example, with a design capacity of 6,000 mAh, a current full-charge capacity of 5,040 mAh (84% health), and 3,528 mAh remaining, the menu bar shows `59%` and the dropdown shows `58.8%`. System Charge is still available from the dropdown and can be selected as the menu bar display mode in Preferences.

True Charge is a design-capacity-relative estimate. It is **not** a runtime prediction, and it does **not** modify macOS's own state-of-charge measurement.

## Features

- Percentage and a crisp, native-style vector battery icon in the menu bar; the icon fill follows True Charge or System Charge, with yellow fill in Low Power Mode, red fill when critically low (≤10%), and a lightning bolt while plugged in.
- When the battery itself reports 100% (fully charged), the battery outline turns green while the menu bar percentage keeps showing the true charge value (for example, `77%` on a degraded battery) and the text stays in the standard menu bar color.
- Toggle macOS **Low Power Mode** directly from the dropdown menu (with an on/off checkmark); macOS asks for an administrator password once per change.
- Native dropdown with power source, charging state, System Charge, Battery Health, True Charge, segmented capacity bar, Design/Maximum Capacity, Remaining Charge, Cycle Count, Temperature, and Condition.
- App icon is a black-on-white smile glyph, shown in the Preferences header and README hero screenshot.
- Preferences: display mode (True Charge or System Charge), Show percentage (optional icon-only mode), and opt-in Launch at login.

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

True Charge never changes system preferences except when you explicitly toggle **Low Power Mode** from its dropdown menu. Menu bar item ordering is controlled by macOS and can be rearranged with ⌘-drag.

## Usage

- Click the menu bar item to open or close the telemetry dropdown.
- `Preferences…` opens a small native settings window:
  - **Display mode** — True Charge (default) or System Charge. The menu bar percentage and icon fill both follow this selection.
  - **Show percentage in menu bar** — enabled by default; turn it off for icon-only mode.
  - **Launch at login** — opt-in via `ServiceManagement` (`SMAppService.mainApp`); approval may be requested in System Settings → General → Login Items on first enable.
- `Low Power Mode` toggles macOS Low Power Mode on or off (`pmset -a lowpowermode 0|1`); macOS prompts for an administrator password once per change.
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
# → dist/TrueCharge-1.1.1.dmg
```

The Xcode project itself is ad-hoc signed (`CODE_SIGN_IDENTITY = "-"`) so it builds and runs without a developer account. The DMG script automatically re-signs the app with a **Developer ID Application** identity if one is present in the keychain, with the hardened runtime and a secure timestamp.


## Data privacy notes

True Charge reads battery data directly from IOKit on the main process without shelling out to commands such as `ioreg` or `system_profiler`.

- System percentage, power source, charging state, and condition come from the IOKit power-source APIs (`IOPSCopyPowerSourcesInfo`, `IOPSCopyPowerSourcesList`, `IOPSGetPowerSourceDescription`).
- Raw capacities, cycle count, and temperature come from the `AppleSmartBattery` IORegistry entry (`DesignCapacity`, `AppleRawMaxCapacity`, `AppleRawCurrentCapacity`, `CycleCount`, `Temperature`).
- Low Power Mode comes from `ProcessInfo.isLowPowerModeEnabled`.
- Change notifications come from `IOPSNotificationCreateRunLoopSource`, plus wake and power-state notifications.


## License

[MIT](LICENSE)
