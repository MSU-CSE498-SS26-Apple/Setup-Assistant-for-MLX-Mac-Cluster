//
//  ThunderboltDiscovery.swift
//  ClusterSetupAssistant
//

import Foundation
import IOKit

enum ThunderboltDiscovery {

    static func discoverLocalPorts() throws -> [TBPort] {
        let localUUIDMap = buildLocalUUIDMap()

        var ports: [TBPort] = []
        var connectedControllerIDs = Set<UInt64>()
        var xIterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOThunderboltXDomainLink"),
            &xIterator
        ) == KERN_SUCCESS {
            defer { IOObjectRelease(xIterator) }

            var service = IOIteratorNext(xIterator)
            while service != 0 {
                defer { IOObjectRelease(service); service = IOIteratorNext(xIterator) }

                guard let peerUUID = stringProperty(service, key: "Domain UUID"),
                      !peerUUID.isEmpty else { continue }

                // Walk up 4 levels: XDomainLink → Port → Switch → Port → Controller
                guard let controller = ancestor(of: service, steps: 4) else { continue }
                defer { IOObjectRelease(controller) }

                let controllerID = registryEntryID(controller)
                connectedControllerIDs.insert(controllerID)

                let localUUID = localUUIDMap[controllerID] ?? "controller-\(controllerID)"
                let ifaceName = bsdNameForController(controller) ?? "thunderbolt-\(controllerID)"

                ports.append(TBPort(
                    interface: ifaceName,
                    portUUID: localUUID,
                    connectedToUUID: peerUUID
                ))
            }
        }

        var cIterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOThunderboltControllerType5"),
            &cIterator
        ) == KERN_SUCCESS {
            defer { IOObjectRelease(cIterator) }

            var controller = IOIteratorNext(cIterator)
            while controller != 0 {
                defer { IOObjectRelease(controller); controller = IOIteratorNext(cIterator) }

                let controllerID = registryEntryID(controller)
                guard !connectedControllerIDs.contains(controllerID) else { continue }

                let localUUID = localUUIDMap[controllerID] ?? "controller-\(controllerID)"
                let ifaceName = bsdNameForController(controller) ?? "thunderbolt-\(controllerID)"

                ports.append(TBPort(
                    interface: ifaceName,
                    portUUID: localUUID,
                    connectedToUUID: nil
                ))
            }
        }

        return ports
    }
    
    private static func buildLocalUUIDMap() -> [UInt64: String] {
        var map: [UInt64: String] = [:]

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOThunderboltControllerType5"),
            &iterator
        ) == KERN_SUCCESS else { return map }
        defer { IOObjectRelease(iterator) }

        var controller = IOIteratorNext(iterator)
        while controller != 0 {
            defer { IOObjectRelease(controller); controller = IOIteratorNext(iterator) }

            let controllerID = registryEntryID(controller)
            if let uuid = localNodeUUID(ofController: controller) {
                map[controllerID] = uuid
            }
        }

        return map
    }

    private static func localNodeUUID(ofController controller: io_service_t) -> String? {
        var childIterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(controller, kIOServicePlane, &childIterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(childIterator) }

        var child = IOIteratorNext(childIterator)
        while child != 0 {
            defer { IOObjectRelease(child); child = IOIteratorNext(childIterator) }

            var classBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(child, &classBuf)

            if String(cString: classBuf) == "IOThunderboltLocalNode" {
                return stringProperty(child, key: "Domain UUID")
            }
        }
        return nil
    }

    private static func bsdNameForController(_ controller: io_service_t) -> String? {
        var childIterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(controller, kIOServicePlane, &childIterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(childIterator) }

        var child = IOIteratorNext(childIterator)
        while child != 0 {
            defer { IOObjectRelease(child); child = IOIteratorNext(childIterator) }

            var classBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(child, &classBuf)

            if String(cString: classBuf) == "IOThunderboltLocalNode" {
                if let bsd = bsdNameInChildren(of: child) { return bsd }
            }

            if let bsd = stringProperty(child, key: "BSD Name") { return bsd }
        }
        return nil
    }

    private static func bsdNameInChildren(of entry: io_service_t) -> String? {
        var childIterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &childIterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(childIterator) }

        var child = IOIteratorNext(childIterator)
        while child != 0 {
            defer { IOObjectRelease(child); child = IOIteratorNext(childIterator) }
            if let bsd = stringProperty(child, key: "BSD Name") { return bsd }
        }
        return nil
    }

    private static func ancestor(of entry: io_registry_entry_t, steps: Int) -> io_registry_entry_t? {
        var current: io_registry_entry_t = entry
        IOObjectRetain(current)

        for _ in 0..<steps {
            var parent: io_registry_entry_t = 0
            let result = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            guard result == KERN_SUCCESS, parent != 0 else { return nil }
            current = parent
        }

        return current
    }

    private static func stringProperty(_ service: io_service_t, key: String) -> String? {
        let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )
        return value?.takeRetainedValue() as? String
    }

    private static func registryEntryID(_ service: io_service_t) -> UInt64 {
        var entryID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &entryID)
        return entryID
    }
}
