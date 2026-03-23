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
        
        let ringOrder = computeRingOrder(tbHosts: tbHosts)

//        let reorderedNodes = ringOrder.compactMap { uuid in
//            nodes.first { $0.hostUUID == uuid }
//        }
        
        // trying smth new with the graph nodes
        let reorderedNodes: [HostInfo] = {
            var ordered = ringOrder.compactMap { uuid in
                nodes.first { $0.hostUUID == uuid }
            }
            // append any nodes not reached by ring traversal (disconnected but still present)
            let orderedUUIDs = Set(ordered.map { $0.hostUUID })
            for node in nodes where !orderedUUIDs.contains(node.hostUUID) {
                ordered.append(node)
            }
            return ordered
        }()
        
        // rebuild edges using reorderedNodes indices instead of tbHosts indices
        let reorderedEdges: [GraphEdge] = edges.compactMap { edge in
            let fromUUID = nodes[safe: edge.from]?.hostUUID ?? ""
            let toUUID = nodes[safe: edge.to]?.hostUUID ?? ""
            guard
                let newFrom = reorderedNodes.firstIndex(where: { $0.hostUUID == fromUUID }),
                let newTo = reorderedNodes.firstIndex(where: { $0.hostUUID == toUUID })
            else { return nil }
            return GraphEdge(from: newFrom, to: newTo, weight: edge.weight, type: edge.type)
        }

//        return GraphModel(
//            nodes: reorderedNodes,
//            matrix: matrix,
//            edges: edges,
//            ipAssignments: ipAssignments
//        )
        return GraphModel(
            nodes: reorderedNodes,
            matrix: matrix,
            edges: reorderedEdges,
            ipAssignments: ipAssignments
        )
    }
    
    static func computeRingOrder(tbHosts: [TBHost]) -> [String] {
        var portToHost: [String: String] = [:]
        for host in tbHosts {
            for port in host.ports {
                portToHost[port.portUUID] = host.hostUUID
            }
        }

        var adjacency: [String: [String]] = [:]
        for host in tbHosts {
            for port in host.ports {
                if let remotePortUUID = port.connectedToUUID,
                   let remoteHostUUID = portToHost[remotePortUUID] {
                    adjacency[host.hostUUID, default: []].append(remoteHostUUID)
                }
            }
        }

        // Start from an endpoint (degree-1 node) so the walk traverses the full chain.
        // A middle node only has one unvisited neighbor after the first step, so starting
        // there causes the walk to dead-end after 2 nodes and leave the rest unvisited.
        // Prefer degree-1; fall back to any node if the topology is a closed ring.
        let startHost = tbHosts.first(where: { (adjacency[$0.hostUUID]?.count ?? 0) == 1 })
            ?? tbHosts.first
        guard let start = startHost?.hostUUID else { return [] }

        var order: [String] = []
        var visited = Set<String>()
        var current = start
        var previous: String? = nil

        while !visited.contains(current) {
            order.append(current)
            visited.insert(current)

            let neighbors = adjacency[current] ?? []
            let next = neighbors.first { $0 != previous }

            previous = current
            guard let next else { break }
            current = next
        }

        return order
    }
    
}
