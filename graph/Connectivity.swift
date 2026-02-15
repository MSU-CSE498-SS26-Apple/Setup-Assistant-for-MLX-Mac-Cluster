//
//  Connectivity.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// NxN connectivity matrix
// rows and cols correspond to TBHosts in the same order as tbHosts array
// entry [i][j] is number of ports on host i connected to host j
// host i reports connections to host j
func makeConnectivityMatrix(tbHosts: [TBHost], uuidReverseIndex: ReverseIndex) -> [[Int]] {
    let n = tbHosts.count // num of hosts
    var matrix = Array(repeating: Array(repeating: 0, count: n), count: n)

    // populate matrix
    for (i, host) in tbHosts.enumerated() {
        for port in host.ports {
            guard let peerUUID = port.connectedToUUID else { continue } // skip if no connection
            guard let (j, _) = uuidReverseIndex[peerUUID] else { continue } // skip if peer not found
            matrix[i][j] += 1
        }
    }

    return matrix
}

// convert connectivity matrix to list of edges
// each edge represents bidirectional connections between two hosts
func edgesFromMatrix(_ m: [[Int]], type: String = "thunderbolt") -> [GraphEdge] {
    let n = m.count
    var edges: [GraphEdge] = []

    for i in 0..<n {
        for j in (i + 1)..<n {
            let w = m[i][j] // don't double count
            if w > 0 {
                edges.append(GraphEdge(from: i, to: j, weight: w, type: type))
            }
        }
    }
    return edges
}

//func edgesFromMatrix(_ m: [[Int]], type: String = "thunderbolt") -> [GraphEdge] {
//    let n = m.count
//    var edges: [GraphEdge] = []
//
//    // iterate upper triangle of matrix to avoid duplicates
//    for i in 0..<n {
//        // ok so j starts from i+1 to avoid self-loops and duplicates
//        for j in (i + 1)..<n {
//            let w = m[i][j] + m[j][i]
//            // only add edge if there's at least one connection
//            if w > 0 {
//                edges.append(GraphEdge(from: i, to: j, weight: w, type: type))
//            }
//        }
//    }
//    return edges
//}



