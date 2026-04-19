//
//  Export.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

enum GraphExport {

    static func toDict(_ graph: GraphModel) -> [String: Any] {
        let nodes: [[String: Any]] = graph.nodes.map { n in
            var d: [String: Any] = [
                "hostUUID": n.hostUUID,
                "name": n.name,
                "ip": n.ip,
                "wifiConnected": n.wifiConnected,
                "wifiMAC": n.wifiMAC
            ]
            if let ssid = n.wifiSSID { d["wifiSSID"] = ssid }
            return d
        }

        let edges: [[String: Any]] = graph.edges.map { e in
            [
                "from": e.from,
                "to": e.to,
                "type": e.type,
                "weight": e.weight
            ]
        }

        var ipAssignments: [String: Any] = [:]
        if let assignments = graph.ipAssignments {
            for (hostUUID, edgeDict) in assignments {
                var inner: [String: Any] = [:]
                for (edgeIndex, interfaceIP) in edgeDict {
                    inner[edgeIndex] = ["interface": interfaceIP.interface, "ip": interfaceIP.ip]
                }
                ipAssignments[hostUUID] = inner
            }
        }

        return [
            "nodes": nodes,
            "matrix": graph.matrix,
            "edges": edges,
            "ipAssignments": ipAssignments
        ]
    }

    static func toJSON(_ graph: GraphModel) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(graph)
        return String(data: data, encoding: .utf8) ?? ""
    }
}

func printConnectivitySummary(nodes: [HostInfo], edges: [GraphEdge]) {
    print("\n CONNECTIONS")
    for e in edges {
        guard e.from < nodes.count, e.to < nodes.count else { continue }
        let a = nodes[e.from].name
        let b = nodes[e.to].name
        print(" \(a) <-> \(b) (links=\(e.weight))")
    }
}
