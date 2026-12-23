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
    private(set) var currentReading: BatteryReading?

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
            Task { @MainActor in
                self?.finishRefresh(result)
            }
        }
    }

    private func finishRefresh(_ result: Result<BatterySnapshot, Error>) {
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
