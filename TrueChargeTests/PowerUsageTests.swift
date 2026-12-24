import XCTest
@testable import TrueCharge

final class PowerUsageTests: XCTestCase {
    private func sample(
        energy: UInt64,
        start: UInt64 = 1,
        path: String
    ) -> ProcessEnergySample {
        ProcessEnergySample(startAbstime: start, energyNanojoules: energy, path: path)
    }

    func testAggregatesHelpersUnderAppAndRanksTopThree() {
        let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        let chromeHelper = "/Applications/Google Chrome.app/Contents/Frameworks/Chrome Helper"
        let notes = "/Applications/Notes.app/Contents/MacOS/Notes"
        let cli = "/usr/bin/foo"
        let reused = "/Applications/Reused.app/Contents/MacOS/Reused"

        let previous: [Int32: ProcessEnergySample] = [
            1: sample(energy: 0, path: chrome),
            2: sample(energy: 0, path: chromeHelper),
            3: sample(energy: 0, path: notes),
            4: sample(energy: 0, path: cli),
            5: sample(energy: 0, start: 1, path: reused)
        ]
        let current: [Int32: ProcessEnergySample] = [
            1: sample(energy: 2_000_000_000, path: chrome),
            2: sample(energy: 1_000_000_000, path: chromeHelper),
            3: sample(energy: 2_000_000_000, path: notes),
            4: sample(energy: 1_000_000_000, path: cli),
            // PID reused by a new process: skipped because the start time differs.
            5: sample(energy: 9_000_000_000, start: 2, path: reused),
            // New process with no baseline: skipped.
            6: sample(energy: 9_000_000_000, path: "/Applications/New.app/Contents/MacOS/New")
        ]

        let result = PowerUsage.topApps(previous: previous, current: current, elapsed: 2.0)

        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[0].name, "Google Chrome")
        XCTAssertEqual(result[0].watts, 1.5, accuracy: 0.0001)
        XCTAssertEqual(result[1].name, "Notes")
        XCTAssertEqual(result[1].watts, 1.0, accuracy: 0.0001)
        XCTAssertEqual(result[2].name, "foo")
        XCTAssertEqual(result[2].watts, 0.5, accuracy: 0.0001)
    }

    func testNestedAppBundleResolvesToEnclosingApp() {
        let widget = "/System/Applications/Weather.app/Contents/PlugIns/WeatherWidget.appex/Contents/MacOS/WeatherWidget"
        XCTAssertEqual(PowerUsage.appName(forPath: widget), "Weather")
    }
}
