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
                guard let ifaceName = bsdNameForController(controller) else {
                    continue
                }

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
        guard let localNode = firstChild(of: controller, className: "IOThunderboltLocalNode") else { return nil }
        defer { IOObjectRelease(localNode) }
        return stringProperty(localNode, key: "Domain UUID")
    }

    private static func bsdNameForController(_ controller: io_service_t) -> String? {
        // controller → IOThunderboltLocalNode
        guard let localNode = firstChild(of: controller, className: "IOThunderboltLocalNode") else { return nil }
        defer { IOObjectRelease(localNode) }

        // → AppleThunderboltIPService
        guard let ipService = firstChild(of: localNode, className: "AppleThunderboltIPService") else { return nil }
        defer { IOObjectRelease(ipService) }

        // → AppleThunderboltIPPort
        guard let ipPort = firstChild(of: ipService, className: "AppleThunderboltIPPort") else { return nil }
        defer { IOObjectRelease(ipPort) }

        // → IOEthernetInterface
        guard let ethInterface = firstChild(of: ipPort, className: "IOEthernetInterface") else { return nil }
        defer { IOObjectRelease(ethInterface) }

        // → BSD Name
        return stringProperty(ethInterface, key: "BSD Name")
    }

    private static func firstChild(of entry: io_registry_entry_t, className: String) -> io_registry_entry_t? {
        var childIterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &childIterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(childIterator) }

        var child = IOIteratorNext(childIterator)
        while child != 0 {
            var classBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(child, &classBuf)
            if String(cString: classBuf) == className {
                return child // caller must release
            }
            IOObjectRelease(child)
            child = IOIteratorNext(childIterator)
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
