//
//  ThunderboltMonitor.swift
//  ClusterSetupAssistant
//

import Foundation
import IOKit

final class ThunderboltMonitor {

    var onChange: (([TBPort]) -> Void)?

    private var notificationPort: IONotificationPortRef?
    private var interestIterators: [io_object_t] = []  // one per controller
    private let queue = DispatchQueue(label: "com.clustersetup.tbmonitor", qos: .userInitiated)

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

        // Register general interest notification on every TB controller.
        // kIOGeneralInterest fires when any property in the controller subtree changes,
        // including when IOThunderboltXDomainLink appears or disappears.
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOThunderboltControllerType5"),
            &iterator
        ) == KERN_SUCCESS else {
            print("[ThunderboltMonitor] No TB controllers found")
            return
        }
        defer { IOObjectRelease(iterator) }

        let selfPtr = Unmanaged.passRetained(self).toOpaque()

        let interestCallback: IOServiceInterestCallback = { refcon, _, _, _ in
            guard let refcon else { return }
            let monitor = Unmanaged<ThunderboltMonitor>.fromOpaque(refcon).takeUnretainedValue()
            monitor.portStateChanged()
        }

        var controller = IOIteratorNext(iterator)
        var count = 0
        while controller != 0 {
            var interestNotification: io_object_t = 0
            let result = IOServiceAddInterestNotification(
                port,
                controller,
                kIOGeneralInterest,
                interestCallback,
                selfPtr,
                &interestNotification
            )
            if result == KERN_SUCCESS {
                interestIterators.append(interestNotification)
                count += 1
            } else {
                print("[ThunderboltMonitor] Failed to register interest on controller: \(result)")
            }
            IOObjectRelease(controller)
            controller = IOIteratorNext(iterator)
        }

        print("[ThunderboltMonitor] Started — watching \(count) TB controller(s) for state changes")

        // Initial scan
        portStateChanged()
    }

    func stop() {
        for obj in interestIterators {
            IOObjectRelease(obj)
        }
        interestIterators.removeAll()

        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }
        print("[ThunderboltMonitor] Stopped")
    }

    private func portStateChanged() {
        print("[ThunderboltMonitor] portStateChanged() called")
        // Short delay to let IOKit settle before scanning
        queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            let ports = (try? ThunderboltDiscovery.discoverLocalPorts()) ?? []
            print("[ThunderboltMonitor] Port state changed — \(ports.count) port(s), \(ports.filter { $0.connectedToUUID != nil }.count) connected")
            DispatchQueue.main.async {
                self.onChange?(ports)
            }
        }
    }

    deinit {
        stop()
    }
}
