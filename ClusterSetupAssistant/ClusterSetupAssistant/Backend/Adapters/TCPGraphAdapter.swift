//
//  TCPGraphAdapter.swift
//  
//
//  Created by Amelia Marine on 2/6/26.
//

import Foundation

enum TCPGraphAdapter {

    static func makeHostInfos(from peers: [[String: Any]]) -> [HostInfo] {
        peers.compactMap { peer in
            guard
                let uuid = peer["node_id"] as? String,
                let name = peer["hostname"] as? String
            else {
                return nil
            }

            let ip = (peer["ip_addresses"] as? [String])?.first ?? ""

            return HostInfo(
                hostUUID: uuid,
                name: name,
                ip: ip,
                wifiConnected: false,   // can be filled later
                wifiSSID: nil,
                wifiMAC: ""
            )
        }
    }
    
    static func makeTBHosts(from hosts: [HostInfo], peers: [[String: Any]]) -> [TBHost] {

        // node_id -> peer dict
        let peerByID: [String: [String: Any]] = Dictionary(
            uniqueKeysWithValues: peers.compactMap { p in
                guard let id = p["node_id"] as? String else { return nil }
                return (id, p)
            }
        )

        func decodePorts(_ peer: [String: Any]) -> [TBPort] {
            guard let raw = peer["tb_ports"] as? [[String: Any]] else { return [] }

            return raw.compactMap { item in
                guard
                    let iface = item["interface"] as? String,
                    let portUUID = item["portUUID"] as? String
                else { return nil }

                // connectedToUUID is optional so it's fine if it's missing or not a string
                let connected: String?
                if let s = item["connectedToUUID"] as? String { connected = s }
                else { connected = nil }

                return TBPort(interface: iface, portUUID: portUUID, connectedToUUID: connected)
            }
        }

        print("makeTBHosts: building TBHost list for \(hosts.count) hosts")

        return hosts.map { h in
            let peer = peerByID[h.hostUUID] ?? [:]
            let ports = decodePorts(peer)
            print("makeTBHosts: host \(h.hostUUID) ports =", ports.count)
            return TBHost(hostUUID: h.hostUUID, ports: ports)
        }
    }
    
//    static func makeTBHosts(from hosts: [HostInfo]) -> [TBHost] {
//        // only fill TB ports for local host, since we don't have a way to get TB topology for other hosts yet
//        // remote hosts have empty ports so TBD
//        let localUUID = hosts.first?.hostUUID // ideally should match the local host's UUID from bonjour
//
//        let localPorts: [TBPort]
//        // catch any errors from TB discovery and just return empty ports if it fails
//        do {
//            localPorts = try ThunderboltDiscovery.discoverLocalPorts()
//        } catch {
//            print("TB discovery failed:", error)
//            localPorts = []
//        }
//
//        // if localUUID is nil, this will just return empty ports for all hosts which is fine since we won't be able to match any host host anyway
//        return hosts.map { h in
//            if h.hostUUID == localUUID {
//                return TBHost(hostUUID: h.hostUUID, ports: localPorts)
//            } else {
//                return TBHost(hostUUID: h.hostUUID, ports: [])
//            }
//        }
//    }

//    static func makeStubTBHosts(from hosts: [HostInfo]) -> [TBHost] {
//        hosts.map { host in
//            TBHost(
//                hostUUID: host.hostUUID,
//                ports: []   // no TB topology yet
//            )
//        }
//    }
}
