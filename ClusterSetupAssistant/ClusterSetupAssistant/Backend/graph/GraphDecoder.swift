//
//  GraphDecoder.swift
//  
//
//  Created by Amelia Marine on 2/7/26.
//

import Foundation

enum GraphDecoder {

    static func decodeAndApply(_ json: [String: Any]) {
        guard
            let nodesJSON = json["nodes"] as? [[String: Any]],
            let edgesJSON = json["edges"] as? [[String: Any]],
            let matrix = json["matrix"] as? [[Int]]
        else {
            print("Invalid graph payload")
            return
        }

        let nodes = nodesJSON.compactMap { GraphNode(json: $0) }
        let edges = edgesJSON.compactMap { GraphEdge(json: $0) }

        let graph = GraphModel(
            nodes: nodes,
            edges: edges,
            matrix: matrix
        )

        GraphState.shared.update(graph: graph)
    }
}
