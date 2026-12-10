import Foundation
import Observation
import UIKit

/// Battery and free-space information for the Tonight screen.
@MainActor
@Observable
final class DeviceMonitor {
    private(set) var batteryLevel: Float = -1
    private(set) var isCharging = false
    private(set) var availableBytes: Int64 = 0
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    /// The simulator reports -1; in that case no hint is shown.
    var shouldSuggestPlugging: Bool { batteryLevel >= 0 && batteryLevel < 0.5 && !isCharging }
    var hasEnoughSpace: Bool { availableBytes >= ClipStore.minimumFreeBytes }

    func start() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        refresh()
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func refresh() {
        let device = UIDevice.current
        batteryLevel = device.batteryLevel
        isCharging = device.batteryState == .charging || device.batteryState == .full
        availableBytes = ClipStore.availableBytes()
    }
}
