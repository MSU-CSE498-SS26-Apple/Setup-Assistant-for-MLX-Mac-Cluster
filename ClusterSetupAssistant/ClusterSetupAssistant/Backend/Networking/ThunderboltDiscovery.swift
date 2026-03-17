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

                guard let controller = findController(from: service) else { continue }
                defer { IOObjectRelease(controller) }

                let controllerID = registryEntryID(controller)
                connectedControllerIDs.insert(controllerID)

                guard let localUUID = localUUIDMap[controllerID] else { continue }
                guard let ifaceName = bsdNameForController(controller) else { continue }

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
                defer { IOObjectRelease(controller); controller = IOIteratorNext(controller) }

                let controllerID = registryEntryID(controller)
                guard !connectedControllerIDs.contains(controllerID) else { continue }

                guard let localUUID = localUUIDMap[controllerID] else { continue }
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
        guard let localNode = findDescendant(of: controller, className: "IOThunderboltLocalNode") else { return nil }
        defer { IOObjectRelease(localNode) }
        return stringProperty(localNode, key: "Domain UUID")
    }

    private static func bsdNameForController(_ controller: io_service_t) -> String? {
        guard let localNode = findDescendant(of: controller, className: "IOThunderboltLocalNode") else { return nil }
        defer { IOObjectRelease(localNode) }

        guard let ipService = findDescendant(of: localNode, className: "AppleThunderboltIPService") else { return nil }
        defer { IOObjectRelease(ipService) }

        guard let ipPort = findDescendant(of: ipService, className: "AppleThunderboltIPPort") else { return nil }
        defer { IOObjectRelease(ipPort) }

        guard let ethInterface = findDescendant(of: ipPort, className: "IOEthernetInterface") else { return nil }
        defer { IOObjectRelease(ethInterface) }

        return stringProperty(ethInterface, key: "BSD Name")
    }

    private static func findController(from entry: io_registry_entry_t) -> io_registry_entry_t? {
        var current: io_registry_entry_t = entry
        IOObjectRetain(current)

        while true {
            var parent: io_registry_entry_t = 0
            if IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) != KERN_SUCCESS {
                IOObjectRelease(current)
                return nil
            }

            IOObjectRelease(current)
            current = parent

            var classBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(current, &classBuf)
            let className = String(cString: classBuf)

            if className.contains("ThunderboltController") {
                return current
            }
        }
    }

    private static func findDescendant(of entry: io_registry_entry_t, className: String) -> io_registry_entry_t? {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var child = IOIteratorNext(iterator)
        while child != 0 {
            var classBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(child, &classBuf)
            let name = String(cString: classBuf)

            if name == className {
                return child
            }

            if let found = findDescendant(of: child, className: className) {
                IOObjectRelease(child)
                return found
            }

            IOObjectRelease(child)
            child = IOIteratorNext(iterator)
        }

        return nil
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
