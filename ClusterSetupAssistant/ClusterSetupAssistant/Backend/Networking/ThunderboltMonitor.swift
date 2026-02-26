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

        // Single retained self pointer shared by all callbacks
        selfPtr = Unmanaged.passRetained(self).toOpaque()
        guard let selfPtr else { return }
        let xdomainDict = IOServiceMatching("IOThunderboltXDomainLink") as NSMutableDictionary
        var addedIterator: io_iterator_t = 0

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

        let addResult = IOServiceAddMatchingNotification(
            port,
            kIOMatchedNotification,
            xdomainDict,
            addCallback,
            selfPtr,
            &addedIterator
        )

        if addResult == KERN_SUCCESS {
            // Drain to arm — required or future callbacks won't fire
            var s = IOIteratorNext(addedIterator)
            while s != 0 { IOObjectRelease(s); s = IOIteratorNext(addedIterator) }
            registeredObjects.append(addedIterator)
            print("[ThunderboltMonitor] Watching for XDomain link appearances (plug-in)")
        } else {
            print("[ThunderboltMonitor] Failed to register XDomain match notification: \(addResult)")
        }
        
        let interestCallback: IOServiceInterestCallback = { refcon, _, _, _ in
            guard let refcon else { return }
            let monitor = Unmanaged<ThunderboltMonitor>.fromOpaque(refcon).takeUnretainedValue()
            monitor.portStateChanged()
        }

        var controllerIterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOThunderboltControllerType5"),
            &controllerIterator
        ) == KERN_SUCCESS else {
            print("[ThunderboltMonitor] No TB controllers found")
            return
        }
        defer { IOObjectRelease(controllerIterator) }

        var controllerCount = 0
        var controller = IOIteratorNext(controllerIterator)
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
                registeredObjects.append(interestNotification)
                controllerCount += 1
            } else {
                print("[ThunderboltMonitor] Failed to register interest on controller: \(result)")
            }
            IOObjectRelease(controller)
            controller = IOIteratorNext(controllerIterator)
        }

        print("[ThunderboltMonitor] Started — watching \(controllerCount) controller(s) for unplug + XDomain for plug-in")

        // Initial scan
        portStateChanged()
    }

    func stop() {
        for obj in registeredObjects {
            IOObjectRelease(obj)
        }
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

    private func portStateChanged() {
        print("[ThunderboltMonitor] portStateChanged() called")
        queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            ThunderboltPreflight.runIfNeeded()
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
