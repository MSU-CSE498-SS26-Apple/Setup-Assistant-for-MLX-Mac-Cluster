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
                wifiConnected: false,
                wifiSSID: nil,
                wifiMAC: "",
                modelName: peer["model_name"] as? String ?? "",
                deviceName: peer["device_name"] as? String ?? name
            )
        }
    }

    static func makeTBHosts(from hosts: [HostInfo], peers: [[String: Any]]) -> [TBHost] {

        let peerByID: [String: [String: Any]] = Dictionary(
            uniqueKeysWithValues: peers.compactMap { p in
                guard let id = p["node_id"] as? String else { return nil }
                return (id, p)
            }
        )

        /// Decode TB port data for each peer.
        func decodePorts(_ peer: [String: Any]) -> [TBPort] {
            guard let raw = peer["tb_ports"] as? [[String: Any]] else { return [] }

            return raw.compactMap { item in
                guard
                    let iface = item["interface"] as? String,
                    let portUUID = item["portUUID"] as? String
                else { return nil }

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
}
