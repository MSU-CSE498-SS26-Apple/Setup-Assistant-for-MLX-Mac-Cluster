//
//  Export.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// export graph to dict or JSON
enum GraphExport {
    // dict
    static func toDict(_ graph: GraphModel) -> [String: Any] {
        // nodes
        let nodes: [[String: Any]] = graph.nodes.map { n in var d: [String: Any] = [
                "hostUUID": n.hostUUID,
                "name": n.name,
                "ip": n.ip,
                "wifiConnected": n.wifiConnected,
                "wifiMAC": n.wifiMAC
            ]
            // ssid optional
            if let ssid = n.wifiSSID { d["wifiSSID"] = ssid }
            return d
        }

        // edges
        let edges: [[String: Any]] = graph.edges.map { e in
            [
                "from": e.from,
                "to": e.to,
                "type": e.type,
                "weight": e.weight
            ]
        }

        // ip assignments for each host
        let ipAssignments: [String: Any] =
            graph.ipAssignments?.mapValues { arr in
                arr.map { ["interface": $0.interface, "ip": $0.ip] }
            } ?? [:]


        return [
            "nodes": nodes,
            "matrix": graph.matrix,
            "edges": edges,
            "ipAssignments": ipAssignments
        ]
    }

    // JSON
    static func toJSON(_ graph: GraphModel) throws -> String {
        let encoder = JSONEncoder() // formatting
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(graph)
        return String(data: data, encoding: .utf8) ?? "" // conv to string
    }
}

// export graph to dictionary
//func exportGraphJSON(_ graph: GraphModel) -> String {
//    do {
//        return try GraphExport.toJSON(graph)
//    } catch {
//        return "JSON export failed: \(error)"
//    }
//}

// summary of connectivity for debugging
func printConnectivitySummary(nodes: [HostInfo], edges: [GraphEdge]) {
    print("\n CONNECTIONS")
    for e in edges {
        guard e.from < nodes.count, e.to < nodes.count else { continue } // avoid out-of-bounds, no crash
        let a = nodes[e.from].name
        let b = nodes[e.to].name
        print(" \(a) <-> \(b) (links=\(e.weight))")
    }
}
