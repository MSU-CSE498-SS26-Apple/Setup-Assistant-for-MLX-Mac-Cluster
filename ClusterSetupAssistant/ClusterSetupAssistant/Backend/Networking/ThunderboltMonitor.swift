//
//  ThunderboltMonitor.swift
//  ClusterSetupAssistant
//

import Foundation
import IOKit
import IOKit.usb


final class ThunderboltMonitor {

    var onChange: (([TBPort]) -> Void)?

    private var notificationPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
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

        let matchingDict = IOServiceMatching("IOThunderboltPort") as NSMutableDictionary

        let selfPtr = Unmanaged.passRetained(self).toOpaque()

        // Watch for new TB ports (connect)
        let addCallback: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let monitor = Unmanaged<ThunderboltMonitor>.fromOpaque(refcon).takeUnretainedValue()
            // Drain the iterator — required or notifications stop firing
            var service = IOIteratorNext(iterator)
            while service != 0 {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            monitor.portStateChanged()
        }

        // Watch for removed TB ports (disconnect)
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

        let addResult = IOServiceAddMatchingNotification(
            port,
            kIOMatchedNotification,
            matchingDict,
            addCallback,
            selfPtr,
            &addedIterator
        )

        let removeResult = IOServiceAddMatchingNotification(
            port,
            kIOTerminatedNotification,
            matchingDict,
            removeCallback,
            selfPtr,
            &removedIterator
        )

        if addResult != KERN_SUCCESS || removeResult != KERN_SUCCESS {
            print("[ThunderboltMonitor] Failed to register notifications")
            return
        }

        // Drain both iterators once to arm the notifications —
        // IOKit requires this before it will fire any future callbacks
        var s = IOIteratorNext(addedIterator)
        while s != 0 { IOObjectRelease(s); s = IOIteratorNext(addedIterator) }

        s = IOIteratorNext(removedIterator)
        while s != 0 { IOObjectRelease(s); s = IOIteratorNext(removedIterator) }

        print("[ThunderboltMonitor] Started — listening for Thunderbolt connect/disconnect")

        // Do an initial scan so caller has current state immediately
        portStateChanged()
    }

    func stop() {
        if addedIterator != 0 {
            IOObjectRelease(addedIterator)
            addedIterator = 0
        }
        if removedIterator != 0 {
            IOObjectRelease(removedIterator)
            removedIterator = 0
        }
        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }
        print("[ThunderboltMonitor] Stopped")
    }

    private func portStateChanged() {
        // Small delay to let the OS settle after plug/unplug before we scan
        print("[ThunderboltMonitor] portStateChanged() called") 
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
