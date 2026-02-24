//
//  FinalGraph.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/4/26.
//

import Foundation

enum FinalGraph {
    static func buildGraph(nodes: [HostInfo], tbHosts: [TBHost]) throws -> GraphModel {

        print("tbhosts:", tbHosts)

        let reverse = buildReverseIndex(tbHosts: tbHosts)

        var matrix = makeConnectivityMatrix(tbHosts: tbHosts, uuidReverseIndex: reverse)

        let tbEdges = hostLevelThunderboltEdges(nodes: nodes, tbHosts: tbHosts)

        print("FinalGraph: adding TB edges =", tbEdges.count)
        for e in tbEdges {
            print("  TB edge \(e.from) -> \(e.to)")
        }

        for e in tbEdges {
            matrix[e.from][e.to] += e.weight
            matrix[e.to][e.from] += e.weight
        }

        let edges = edgesFromMatrix(matrix)

        let ipAssignments = try computeIPAssignments(
            tbHosts: tbHosts,
            uuidReverseIndex: reverse
        )

        print("graph model nodes:", nodes)
        print("graph model edges:", edges)
        print("graph model matrix:", matrix)

        return GraphModel(
            nodes: nodes,
            matrix: matrix,
            edges: edges,
            ipAssignments: ipAssignments
        )
    }

    private static func hostLevelThunderboltEdges(
        nodes: [HostInfo],
        tbHosts: [TBHost]
    ) -> [GraphEdge] {

        let connectedHostUUIDs = Set(
            tbHosts
                .filter { $0.ports.contains { $0.connectedToUUID != nil } }
                .map { $0.hostUUID }
        )

        guard !connectedHostUUIDs.isEmpty else { return [] }

        let indexByUUID = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.hostUUID, $0) })

        let connectedIndices = connectedHostUUIDs.compactMap { indexByUUID[$0] }
        guard !connectedIndices.isEmpty else { return [] }

        let allIndices = Array(nodes.indices)

        var edges: [GraphEdge] = []

        if connectedIndices.count == 1 {
            let from = connectedIndices[0]
            for to in allIndices where to != from {
                edges.append(GraphEdge(from: from, to: to, weight: 1, type: "thunderbolt"))
            }
            return edges
        }

        let sorted = connectedIndices.sorted()
        for i in 0..<sorted.count {
            for j in (i + 1)..<sorted.count {
                edges.append(GraphEdge(from: sorted[i], to: sorted[j], weight: 1, type: "thunderbolt"))
            }
        }

        return edges
    }
}
