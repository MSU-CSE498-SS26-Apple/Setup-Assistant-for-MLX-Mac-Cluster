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
        let matrix = makeConnectivityMatrix(tbHosts: tbHosts, uuidReverseIndex: reverse)
        let edges = edgesFromMatrix(matrix)
        
        print("FinalGraph: edges =", edges.count)
        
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
    
}
