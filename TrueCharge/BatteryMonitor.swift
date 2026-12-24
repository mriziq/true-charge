import AppKit
import Foundation
import IOKit.ps

/// Owns telemetry refresh scheduling, coalescing, stale-snapshot retention and change notifications.
@MainActor
final class BatteryMonitor {
    private let provider: BatteryProvider
    private let refreshInterval: TimeInterval
    private let providerQueue = DispatchQueue(label: "com.truecharge.provider", qos: .utility)

    var onReading: ((BatteryReading) -> Void)?
    var onPowerUsage: (([AppPowerUsage]) -> Void)?
    private(set) var currentReading: BatteryReading?
    private(set) var currentPowerApps: [AppPowerUsage] = []

    private var previousEnergySample: (timestamp: Date, processes: [Int32: ProcessEnergySample])?

    private var lastValidReading: BatteryReading?
    private var refreshInFlight = false
    private var pendingRefresh = false
    private var debounceWorkItem: DispatchWorkItem?
    private var timer: Timer?
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var observers: [NSObjectProtocol] = []
    private var isStarted = false

    init(provider: BatteryProvider = IOKitBatteryProvider(), refreshInterval: TimeInterval = 30) {
        self.provider = provider
        self.refreshInterval = refreshInterval
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        refresh()

        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = min(5.0, refreshInterval * 0.2)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        installPowerSourceNotification()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleRefresh() }
        })
        observers.append(center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleRefresh() }
        })
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        timer?.invalidate()
        timer = nil
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        if let source = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            powerSourceRunLoopSource = nil
        }
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    /// Requests a refresh soon, coalescing bursts of notifications.
    func scheduleRefresh(delay: TimeInterval = 0.1) {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Immediately refreshes, used when the menu opens. If a refresh is in flight another runs on completion.
    func refreshNow() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        refresh()
    }

    func refresh() {
        if refreshInFlight {
            pendingRefresh = true
            return
        }
        refreshInFlight = true
        let provider = self.provider
        providerQueue.async { [weak self] in
            let result: Result<BatterySnapshot, Error>
            do {
                result = .success(try provider.readSnapshot())
            } catch {
                result = .failure(error)
            }
            let energy = ProcessEnergySampler.sample()
            let timestamp = Date()
            Task { @MainActor in
                self?.finishRefresh(result, energy: energy, energyTimestamp: timestamp)
            }
        }
    }

    private func finishRefresh(
        _ result: Result<BatterySnapshot, Error>,
        energy: [Int32: ProcessEnergySample]?,
        energyTimestamp: Date
    ) {
        refreshInFlight = false

        switch result {
        case .success(let snapshot):
            if snapshot.hasBattery {
                let reading = BatteryCalculator.reading(from: snapshot, isStale: false)
                lastValidReading = reading
                currentReading = reading
            } else {
                lastValidReading = nil
                currentReading = BatteryCalculator.reading(from: snapshot, isStale: false)
            }

        case .failure:
            if let lastValidReading {
                currentReading = lastValidReading.markedStale()
            } else if currentReading == nil {
                let unavailable = BatterySnapshot(timestamp: Date(), hasBattery: false)
                currentReading = BatteryCalculator.reading(from: unavailable, isStale: false)
            }
        }

        if let currentReading {
            onReading?(currentReading)
        }

        if let energy {
            if let previous = previousEnergySample {
                let elapsed = energyTimestamp.timeIntervalSince(previous.timestamp)
                if elapsed >= 1.0 {
                    let apps = PowerUsage.topApps(
                        previous: previous.processes,
                        current: energy,
                        elapsed: elapsed
                    )
                    currentPowerApps = apps
                    onPowerUsage?(apps)
                }
            }
            previousEnergySample = (energyTimestamp, energy)
        }

        if pendingRefresh {
            pendingRefresh = false
            refresh()
        }
    }

    private func installPowerSourceNotification() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: @convention(c) (UnsafeMutableRawPointer?) -> Void = { rawContext in
            guard let rawContext else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(rawContext).takeUnretainedValue()
            Task { @MainActor in monitor.scheduleRefresh() }
        }
        guard let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = source
    }
}

// MARK: - Per-app power usage

/// One app's estimated average power draw over the last sampling interval.
struct AppPowerUsage: Equatable, Sendable {
    var name: String
    var watts: Double
    /// Path whose Finder icon represents the app (the enclosing `.app` bundle, or the executable).
    var iconPath: String
}

/// Per-process cumulative energy counters captured in one sample.
struct ProcessEnergySample: Equatable, Sendable {
    var startAbstime: UInt64
    var energyNanojoules: UInt64
    var path: String
}

enum PowerUsage {
    /// Maps a process executable path to its enclosing `.app` bundle path, or back to the path itself.
    static func iconPath(forPath path: String) -> String {
        if let range = path.range(of: ".app/") {
            return String(path[..<range.lowerBound]) + ".app"
        }
        return path
    }

    /// Maps a process executable path to its enclosing `.app` name, or the executable name.
    static func appName(forPath path: String) -> String {
        let path = iconPath(forPath: path)
        if path.hasSuffix(".app") {
            return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    /// Aggregates per-process energy deltas into the top apps by average watts.
    static func topApps(
        previous: [Int32: ProcessEnergySample],
        current: [Int32: ProcessEnergySample],
        elapsed: TimeInterval,
        limit: Int = 3
    ) -> [AppPowerUsage] {
        guard elapsed > 0 else { return [] }
        var totals: [String: (watts: Double, iconPath: String)] = [:]
        for (pid, now) in current {
            guard let then = previous[pid],
                  then.startAbstime == now.startAbstime,
                  now.energyNanojoules >= then.energyNanojoules else { continue }
            let watts = Double(now.energyNanojoules - then.energyNanojoules) / elapsed / 1e9
            guard watts > 0 else { continue }
            let name = appName(forPath: now.path)
            var total = totals[name] ?? (0, iconPath(forPath: now.path))
            total.watts += watts
            totals[name] = total
        }
        return totals
            .sorted { $0.value.watts > $1.value.watts }
            .prefix(limit)
            .map { AppPowerUsage(name: $0.key, watts: $0.value.watts, iconPath: $0.value.iconPath) }
    }
}

enum ProcessEnergySampler {
    /// Reads cumulative per-process energy via `ri_energy_nj`.
    /// `// ponytail:` RUSAGE_INFO_V6 only; older macOS returns an error and the section stays empty.
    static func sample() -> [Int32: ProcessEnergySample]? {
        var count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count))
        count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return nil }

        var samples: [Int32: ProcessEnergySample] = [:]
        for pid in pids.prefix(Int(count)) where pid > 0 {
            var info = rusage_info_v6()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { buffer in
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, buffer)
                }
            }
            guard result == 0 else { continue }

            var buffer = [CChar](repeating: 0, count: 4096)
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            guard length > 0 else { continue }
            samples[pid] = ProcessEnergySample(
                startAbstime: info.ri_proc_start_abstime,
                energyNanojoules: info.ri_energy_nj,
                path: String(cString: buffer)
            )
        }
        return samples.isEmpty ? nil : samples
    }
}
