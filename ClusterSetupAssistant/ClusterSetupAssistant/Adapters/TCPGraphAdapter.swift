//
//  TCPGraphAdapter.swift
//  
//
//  Created by Amelia Marine on 2/6/26.
//

import Foundation

enum TCPGraphAdapter {

    /// Convert TCP peer dictionaries into graph HostInfo nodes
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

    static func makeStubTBHosts(from hosts: [HostInfo]) -> [TBHost] {
        hosts.map { host in
            TBHost(
                hostUUID: host.hostUUID,
                ports: []   // no TB topology yet
            )
        }
    }
}
