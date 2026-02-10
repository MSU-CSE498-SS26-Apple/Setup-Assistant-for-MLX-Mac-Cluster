////
////  ThunderboltDiscovery.swift
////  ClusterSetupAssistant
////
////  Created by Constance Chen on 2/8/26.
////
//
//import Foundation
//
//enum ThunderboltDiscovery {
//
//    static func discoverLocalPorts() throws -> [TBPort] {
//        let data = try run("/usr/sbin/system_profiler", ["SPThunderboltDataType", "-json"])
//        let obj = try JSONSerialization.jsonObject(with: data, options: [])
//
//        guard
//            let root = obj as? [String: Any],
//            let buses = root["SPThunderboltDataType"] as? [[String: Any]]
//        else { return [] }
//
//        var ports: [TBPort] = []
//
//        for bus in buses {
//            let busName = (bus["_name"] as? String) ?? "thunderbolt"
//            let localDomain = (bus["domain_uuid_key"] as? String) ?? "unknown-domain"
//
//            // if a device is connected on this bus, it appears under _items
//            let connectedDeviceDomain: String? = {
//                guard let items = bus["_items"] as? [[String: Any]] else { return nil }
//                // usually first item is the connected device
//                return items.first?["domain_uuid_key"] as? String
//            }()
//
//            // receptacle tags look like: receptacle_1_tag, receptacle_2_tag, etc
//            for (k, v) in bus {
//                guard k.hasPrefix("receptacle_"), k.hasSuffix("_tag"),
//                      let tag = v as? [String: Any]
//                else { continue }
//
//                let receptacleID: String = {
//                    if let n = tag["receptacle_id_key"] as? Int { return String(n) }
//                    if let s = tag["receptacle_id_key"] as? String { return s }
//                    return "unknown"
//                }()
//
//                let status = tag["receptacle_status_key"] as? String
//                let isConnected = (status == "receptacle_connected")
//
//                let portUUID = "\(localDomain):receptacle:\(receptacleID)"
//
//                // only set connectedToUUID if receptacle says connected
//                let connectedToUUID = isConnected ? connectedDeviceDomain : nil
//
//                ports.append(
//                    TBPort(
//                        interface: busName, // or "thunderbolt"
//                        portUUID: portUUID,
//                        connectedToUUID: connectedToUUID
//                    )
//                )
//            }
//        }
//
//        var seen = Set<String>()
//        return ports.filter { seen.insert($0.portUUID).inserted }
//    }
//
//    // runs subprocess + stdout capture, throwing on nonzero exit with stderr message
//    private static func run(_ launchPath: String, _ args: [String]) throws -> Data {
//        let p = Process()
//        p.executableURL = URL(fileURLWithPath: launchPath)
//        p.arguments = args
//
//        let out = Pipe()
//        let err = Pipe()
//        p.standardOutput = out
//        p.standardError = err
//
//        try p.run()
//        p.waitUntilExit()
//
//        if p.terminationStatus != 0 {
//            let errData = err.fileHandleForReading.readDataToEndOfFile()
//            let msg = String(data: errData, encoding: .utf8) ?? "unknown error"
//            throw NSError(domain: "ThunderboltDiscovery",
//                          code: Int(p.terminationStatus),
//                          userInfo: [NSLocalizedDescriptionKey: msg])
//        }
//
//        return out.fileHandleForReading.readDataToEndOfFile()
//    }
//}
