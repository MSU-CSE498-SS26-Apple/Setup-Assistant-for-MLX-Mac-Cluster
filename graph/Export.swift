//
//  Export.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// export graph to JSON
func exportGraphJSON(_ graph: GraphModel) -> String {
    // pretty print and sort keys for easier reading
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

    // encode the graph
    do {
        let data = try encoder.encode(graph)
        return String(data: data, encoding: .utf8) ?? "<failed to decode json to string>"
    } catch {
        return "JSON export failed: \(error)"
    }
}

// summary of connectivity for debugging
func printConnectivitySummary(nodes: [HostInfo], edges: [GraphEdge]) {
    print("\n CONNECTIONS")
    for e in edges {
        let a = nodes[e.from].name
        let b = nodes[e.to].name
        print(" \(a) <-> \(b) (links=\(e.weight))")
    }
}
