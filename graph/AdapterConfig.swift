//
//  AdapterConfig.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/4/26.
//

import Foundation

// adapter to convert config models to graph models
struct AdapterConfig {
    // convert ThunderboltHost from config to TBHost for graph
    static func toTBHosts(configTBHosts: [ThunderboltHost]) -> [TBHost] {
        configTBHosts.map { h in
            TBHost(
                hostUUID: h.name, // temp ID, later use real UUID from bonjour
                // mapping ports
                ports: h.ports.map { p in
                    TBPort(
                        interface: p.iface,
                        portUUID: p.uuid,
                        connectedToUUID: p.connected_to
                    )
                }
            )
        }
    }

    static func toHostInfos(configHosts: [Host], tbHosts: [TBHost]) -> [HostInfo] {
        // for now we only reliably have a name/identifier from config
        // fill wifi/mac/ip later from bonjour
        // keep node ordering consistent with tbHosts ordering
        // if paul’s hosts and tbHosts already align by rank, keep same order

        // try to align by index (works if both arrays are same order)
        let n = min(configHosts.count, tbHosts.count)

        // mapping hosts
        return (0..<n).map { i in
            let h = configHosts[i]
            let tb = tbHosts[i]
            return HostInfo(
                hostUUID: tb.hostUUID, // match tbHosts ordering
                name: h.ssh_hostname, // or tb.name if you prefer
                ip: "", // bonjour
                wifiConnected: false, // bonjour
                wifiSSID: nil, // bonjour
                wifiMAC: "" // bonjour
            )
        }
    }
}
