//
//  GraphDecoder.swift
//
//
//  Created by Amelia Marine on 2/7/26.
//

import Foundation

enum GraphDecoder {

    static func decodeAndApply(_ json: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: json)
            let graph = try JSONDecoder().decode(GraphModel.self, from: data)
            
            /// Printdecoded graph before updating shared state
            printClusterSnapshot(graph)

            GraphState.shared.update(graph: graph)

        } catch {
            print("Graph decode failed:", error)
            GraphState.shared.fail(error)
        }
    }
    
    static func printClusterSnapshot(_ graph: GraphModel) {
        print("\n Cluster Info!")

        print("\nNodes:")
        for (i, node) in graph.nodes.enumerated() {
            print("""
            [\(i)]
              hostUUID: \(node.hostUUID)
              name: \(node.name)
              ip: \(node.ip)
              wifiConnected: \(node.wifiConnected?.description ?? "unknown")
              wifiSSID: \(node.wifiSSID ?? "unknown")
            """)
        }

        print("\nEdges:")
        for edge in graph.edges {
            let a = graph.nodes[edge.from].name
            let b = graph.nodes[edge.to].name
            print("  \(a) <-> \(b)  type=\(edge.type)  weight=\(edge.weight)")
        }

        print("\nMatrix:")
        for row in graph.matrix {
            print("  \(row)")
        }

        /// IP assignments may not exist until after topo setup
        if let ips = graph.ipAssignments {
            print("\nIP info:")
            for (hostUUID, edgeDict) in ips {
                print("  \(hostUUID):")
                for (edgeIndex, ip) in edgeDict {
                    print("    [\(edgeIndex)] \(ip.interface) -> \(ip.ip)")
                }
            }
        } else {
            print("\nIP info: (not assigned yet)")
        }

    }

}
