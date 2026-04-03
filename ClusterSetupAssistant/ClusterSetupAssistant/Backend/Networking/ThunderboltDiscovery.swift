//
//  ThunderboltDiscovery.swift
//  ClusterSetupAssistant
//

import Foundation
import SystemConfiguration

// MARK: system_profiler model

private struct ThunderboltRoot: Decodable {
    let SPThunderboltDataType: [ThunderboltDevice]
}

private struct ThunderboltDevice: Decodable {
    let domain_uuid_key: String?
    let receptacle_1_tag: ThunderboltReceptacle
    let _items: [ThunderboltItem]?
}

private struct ThunderboltReceptacle: Decodable {
    let receptacle_id_key: String
}

private struct ThunderboltItem: Decodable {
    let domain_uuid_key: String
}

enum ThunderboltDiscovery {

    /// Discovers local Thunderbolt ports and their peer connections.
    /// Using `system_profiler SPThunderboltDataType` and `SCNetworkInterfaceCopyAll` for getting interface names
    static func discoverLocalPorts() throws -> [TBPort] {
        let ifaceMap = thunderboltInterfaceMap()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPThunderboltDataType", "-json"]

        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()

        try process.run()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard !data.isEmpty,
              let root = try? JSONDecoder().decode(ThunderboltRoot.self, from: data)
        else {
            print("[ThunderboltDiscovery] system_profiler returned no usable data")
            return []
        }

        var ports: [TBPort] = []
        for device in root.SPThunderboltDataType {
            guard let uuid = device.domain_uuid_key, !uuid.isEmpty else { continue }

            let tag = device.receptacle_1_tag.receptacle_id_key
            guard let iface = ifaceMap["Thunderbolt \(tag)"] else {
                print("[ThunderboltDiscovery] No interface for 'Thunderbolt \(tag)' — skipping")
                continue
            }

            let connectedToUUID = device._items?
                .first(where: { !$0.domain_uuid_key.isEmpty })?
                .domain_uuid_key

            ports.append(TBPort(interface: iface, portUUID: uuid, connectedToUUID: connectedToUUID))
        }

        return ports
    }

    /// Finds all Thunderbolt network interfaces and returns them by name.
    /// e.g. "Thunderbolt 1" maps to its system name "en5"
    private static func thunderboltInterfaceMap() -> [String: String] {
        var map: [String: String] = [:]
        guard let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return map }

        for iface in all {
            guard
                let displayName = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?,
                displayName.hasPrefix("Thunderbolt "),
                displayName != "Thunderbolt Bridge",
                let bsdName = SCNetworkInterfaceGetBSDName(iface) as String?
            else { continue }
            map[displayName] = bsdName
        }

        return map
    }
}
