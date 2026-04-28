//
//  ThunderboltMonitor.swift
//  ClusterSetupAssistant
//

import Foundation
import IOKit

final class ThunderboltMonitor {

    var onChange: (([TBPort]) -> Void)?

    private var notificationPort: IONotificationPortRef?
    private var registeredObjects: [io_object_t] = []
    private var selfPtr: UnsafeMutableRawPointer?

    /// Match notifications: fires when a new link object appears (plug-in)
    private static let matchClasses = [
        "IOThunderboltXDomainLink",
        "AppleThunderboltIPService",   // MBP↔MBP peer links on Type7 hardware
    ]

    /// Interest notifications: fires on any state change including unplug
    private static let interestClasses = [
        "IOThunderboltControllerType7", // M4 / Mac16,x
        "AppleThunderboltNHIType7",
        "IOThunderboltSwitchType7",
        "IOThunderboltControllerType5", // M1/M2/M3
        "IOThunderboltControllerType3", // Intel
        "IOThunderboltSwitch",
    ]

    init(onChange: @escaping ([TBPort]) -> Void) {
        self.onChange = onChange
    }

    func start() {
        notificationPort = IONotificationPortCreate(kIOMainPortDefault)
        guard let port = notificationPort else {
            print("[ThunderboltMonitor] Failed to create notification port")
            return
        }

        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

        selfPtr = Unmanaged.passRetained(self).toOpaque()
        guard let selfPtr else { return }

        // MARK: Matching notifications (plug-in events)

        let addCallback: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let monitor = Unmanaged<ThunderboltMonitor>.fromOpaque(refcon).takeUnretainedValue()
            var service = IOIteratorNext(iterator)
            while service != 0 {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            monitor.portStateChanged()
        }

        let removeCallback: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let monitor = Unmanaged<ThunderboltMonitor>.fromOpaque(refcon).takeUnretainedValue()
            var service = IOIteratorNext(iterator)
            while service != 0 {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            monitor.portStateChanged()
        }

        for className in Self.matchClasses {
            /// Appeared
            var addIterator: io_iterator_t = 0
            let addResult = IOServiceAddMatchingNotification(
                port, kIOMatchedNotification,
                IOServiceMatching(className),
                addCallback, selfPtr, &addIterator
            )
            if addResult == KERN_SUCCESS {
                var s = IOIteratorNext(addIterator)
                while s != 0 { IOObjectRelease(s); s = IOIteratorNext(addIterator) }
                registeredObjects.append(addIterator)
                print("[ThunderboltMonitor] Watching matched: \(className)")
            }

            /// Terminated (unplug)
            var removeIterator: io_iterator_t = 0
            let removeResult = IOServiceAddMatchingNotification(
                port, kIOTerminatedNotification,
                IOServiceMatching(className),
                removeCallback, selfPtr, &removeIterator
            )
            if removeResult == KERN_SUCCESS {
                var s = IOIteratorNext(removeIterator)
                while s != 0 { IOObjectRelease(s); s = IOIteratorNext(removeIterator) }
                registeredObjects.append(removeIterator)
                print("[ThunderboltMonitor] Watching terminated: \(className)")
            }
        }

        // MARK: Interest notifications (state changes on controllers/switches)

        let interestCallback: IOServiceInterestCallback = { refcon, _, _, _ in
            guard let refcon else { return }
            Unmanaged<ThunderboltMonitor>.fromOpaque(refcon)
                .takeUnretainedValue()
                .portStateChanged()
        }

        var totalInterestCount = 0

        for className in Self.interestClasses {
            var classIterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(
                kIOMainPortDefault,
                IOServiceMatching(className),
                &classIterator
            ) == KERN_SUCCESS else { continue }

            var service = IOIteratorNext(classIterator)
            while service != 0 {
                var notification: io_object_t = 0
                if IOServiceAddInterestNotification(
                    port, service, kIOGeneralInterest,
                    interestCallback, selfPtr, &notification
                ) == KERN_SUCCESS {
                    registeredObjects.append(notification)
                    totalInterestCount += 1
                }
                IOObjectRelease(service)
                service = IOIteratorNext(classIterator)
            }
            IOObjectRelease(classIterator)
        }

        print("[ThunderboltMonitor] Started — interest notifications on \(totalInterestCount) object(s)")

        portStateChanged()
    }

    func stop() {
        for obj in registeredObjects { IOObjectRelease(obj) }
        registeredObjects.removeAll()

        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }

        if let ptr = selfPtr {
            Unmanaged<ThunderboltMonitor>.fromOpaque(ptr).release()
            selfPtr = nil
        }

        print("[ThunderboltMonitor] Stopped")
    }

    func portStateChanged() {
        print("[ThunderboltMonitor] portStateChanged() called")

        Task { [weak self] in
            guard let self else { return }

            /// Poll until state stabilizes — MBP↔MBP negotiation takes longer
            /// than Mac↔peripheral, so a fixed 250ms is not enough.
            var lastConnectedUUIDs: Set<String> = []
            var stableCount = 0

            for attempt in 1...12 {
                try? await Task.sleep(for: .milliseconds(attempt == 1 ? 300 : 250))

                let ports = (try? ThunderboltDiscovery.discoverLocalPorts()) ?? []
                let connectedUUIDs = Set(ports.compactMap(\.connectedToUUID))

                print("[ThunderboltMonitor] Poll \(attempt)/12 — \(ports.count) port(s), \(connectedUUIDs.count) connected")

                if connectedUUIDs == lastConnectedUUIDs {
                    stableCount += 1
                    if stableCount >= 2 {
                        print("[ThunderboltMonitor] Stable after \(attempt) polls")
                        await MainActor.run { self.onChange?(ports) }
                        return
                    }
                } else {
                    stableCount = 0
                    lastConnectedUUIDs = connectedUUIDs
                }
            }

            /// Timed out — emit whatever we last saw
            let ports = (try? ThunderboltDiscovery.discoverLocalPorts()) ?? []
            await MainActor.run { self.onChange?(ports) }
        }
    }

    deinit {
        stop()
    }
}
