//
//  FinalGraph.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/4/26.
//


import Foundation

enum FinalGraph {
    static func buildGraph(nodes: [HostInfo], tbHosts: [TBHost]) throws -> GraphModel {
        let reverse = buildReverseIndex(tbHosts: tbHosts)
        let matrix = makeConnectivityMatrix(tbHosts: tbHosts, uuidReverseIndex: reverse)

        let edges = edgesFromMatrix(matrix)

        let ipAssignments = try computeIPAssignments(
            tbHosts: tbHosts,
            uuidReverseIndex: reverse
        )

        return GraphModel(
            nodes: nodes,
            matrix: matrix,
            edges: edges,
            ipAssignments: ipAssignments
        )
    }
}
