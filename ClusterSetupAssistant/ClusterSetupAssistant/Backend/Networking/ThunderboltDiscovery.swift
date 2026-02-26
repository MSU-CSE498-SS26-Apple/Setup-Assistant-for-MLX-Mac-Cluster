//
//  ThunderboltDiscovery.swift
//  
//

import Foundation
import IOKit

enum ThunderboltDiscovery {

    // MARK: - Public API

    /// Returns the current Thunderbolt port state by reading directly from the IOKit registry.
    /// Each TBPort represents one physical TB receptacle on this machine.
    static func discoverLocalPorts() throws -> [TBPort] {
        // Build interface name map once: domain UUID -> BSD interface name (e.g. "en1")
        let ifaceMap = buildInterfaceMap()

        var ports: [TBPort] = []
        var seen = Set<String>()

        // Iterate all IOThunderboltPort services in the registry
        let iterator = try matchingIterator(className: "IOThunderboltPort")
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }

            guard let port = extractPort(from: service, ifaceMap: ifaceMap) else { continue }

            // Deduplicate by portUUID
            guard seen.insert(port.portUUID).inserted else { continue }
            ports.append(port)
        }

        return ports
    }

    // MARK: - IOKit helpers

    /// Creates an io_iterator_t for the given IOKit class name. Caller must release.
    private static func matchingIterator(className: String) throws -> io_iterator_t {
        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching(className),
            &iterator
        )
        guard result == KERN_SUCCESS else {
            throw NSError(
                domain: "ThunderboltDiscovery",
                code: Int(result),
                userInfo: [NSLocalizedDescriptionKey: "IOServiceGetMatchingServices failed: \(result)"]
            )
        }
        return iterator
    }

    private static func extractPort(
        from service: io_service_t,
        ifaceMap: [String: String]
    ) -> TBPort? {

        guard let localUUID = stringProperty(service, key: "ThunderboltDomainUUID") else {
            return nil
        }

        let peerUUID = findPeerUUIDRecursively(from: service)

        let ifaceName = interfaceName(for: service, localUUID: localUUID, ifaceMap: ifaceMap)

        return TBPort(
            interface: ifaceName,
            portUUID: localUUID,
            connectedToUUID: peerUUID
        )
    }
    
    private static func findPeerUUIDRecursively(from service: io_service_t) -> String? {

        if let peer = stringProperty(service, key: "ThunderboltPeerDomainUUID"),
           !peer.isEmpty {
            return peer
        }

        var childIterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &childIterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(childIterator) }

        var child = IOIteratorNext(childIterator)
        while child != 0 {
            defer { IOObjectRelease(child); child = IOIteratorNext(childIterator) }

            if let found = findPeerUUIDRecursively(from: child) {
                return found
            }
        }

        return nil
    }

    /// Reads a CFString property from an IOKit service.
    private static func stringProperty(_ service: io_service_t, key: String) -> String? {
        let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )
        return value?.takeRetainedValue() as? String
    }

    /// Reads an integer property from an IOKit service.
    private static func intProperty(_ service: io_service_t, key: String) -> Int? {
        let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )
        return value?.takeRetainedValue() as? Int
    }

    // MARK: - Interface name resolution

    /// Builds a map of ThunderboltDomainUUID -> BSD interface name by walking
    /// the IOKit registry for AppleThunderboltNHIType host controllers.
    private static func buildInterfaceMap() -> [String: String] {
        var map: [String: String] = [:]

        guard let iterator = try? matchingIterator(className: "AppleThunderboltNHIType") else {
            return map
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }

            guard let uuid = stringProperty(service, key: "ThunderboltDomainUUID") else { continue }

            // The BSD name lives on a child IOThunderboltPort or a sibling ethernet service.
            // Most reliable path on Apple Silicon: look for "BSD Name" on this service or
            // its children in the IOService plane.
            if let bsd = bsdName(for: service) {
                map[uuid] = bsd
            }
        }

        // Fallback: also scan IOThunderboltPort services directly for BSD name
        if let portIterator = try? matchingIterator(className: "IOThunderboltPort") {
            defer { IOObjectRelease(portIterator) }
            var portService = IOIteratorNext(portIterator)
            while portService != 0 {
                defer { IOObjectRelease(portService); portService = IOIteratorNext(portIterator) }
                guard let uuid = stringProperty(portService, key: "ThunderboltDomainUUID"),
                      map[uuid] == nil,
                      let bsd = bsdName(for: portService)
                else { continue }
                map[uuid] = bsd
            }
        }

        return map
    }

    /// Attempts to find a "BSD Name" property on a service or its immediate children.
    private static func bsdName(for service: io_service_t) -> String? {
        // Check the service itself first
        if let name = stringProperty(service, key: "BSD Name") {
            return name
        }

        // Check direct children in the IOService plane
        var childIterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &childIterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(childIterator) }

        var child = IOIteratorNext(childIterator)
        while child != 0 {
            defer { IOObjectRelease(child); child = IOIteratorNext(childIterator) }
            if let name = stringProperty(child, key: "BSD Name") {
                return name
            }
        }

        return nil
    }

    /// Resolves a BSD interface name for a given IOThunderboltPort service.
    /// Falls back to a numbered "thunderbolt" name if not found.
    private static func interfaceName(
        for service: io_service_t,
        localUUID: String,
        ifaceMap: [String: String]
    ) -> String {
        // Direct hit from the NHI map
        if let name = ifaceMap[localUUID] {
            return name
        }

        // Try to find it by walking the parent chain
        var parent: io_registry_entry_t = 0
        let result = IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent)
        if result == KERN_SUCCESS, parent != 0 {
            defer { IOObjectRelease(parent) }
            if let name = bsdName(for: parent) {
                return name
            }
        }

        // Last resort: use a stable name derived from the UUID suffix
        return "thunderbolt-\(localUUID.prefix(8))"
    }
}
