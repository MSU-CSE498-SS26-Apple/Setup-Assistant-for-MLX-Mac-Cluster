//
//  ClusterState.swift
//  
//
//  Created by Amelia Marine on 2/5/26.
//

import Foundation
import Combine

final class ClusterState: ObservableObject {

    static let shared = ClusterState()

    @Published var peers: [[String: Any]] = []
    @Published var totalPeers: Int = 0

    private init() {}

    func update(from json: [String: Any]) {
        DispatchQueue.main.async {
            self.totalPeers = json["total_peers"] as? Int ?? 0
            self.peers = json["peers"] as? [[String: Any]] ?? []

            self.buildGraph()
        }
    }

    private func buildGraph() {
        let hosts = TCPGraphAdapter.makeHostInfos(from: peers)
        let tbHosts = TCPGraphAdapter.makeStubTBHosts(from: hosts)

        print("\n Graph Input: ")
        print("--------------------")
        for (i, peer) in peers.enumerated() {
            print("Peer \(i): \(peer)")
        }

        do {
            let graph = try FinalGraph.buildGraph(
                nodes: hosts,
                tbHosts: tbHosts
            )

            print("\n Graph Output: ")
            print("--------------------")
            print("Node count:", graph.nodes.count)
            print("Edge count:", graph.edges.count)

            print("\nConnectivity matrix:")
            for row in graph.matrix {
                print(row)
            }

            print("\nGraph nodes:")
            for node in graph.nodes {
                print("hostUUID=\(node.hostUUID), name=\(node.name), ip=\(node.ip)")
            }

            print("\nGraph edges:")
            for edge in graph.edges {
                print("from=\(edge.from), to=\(edge.to), weight=\(edge.weight)")
            }

        } catch {
            print("\nGraph Build Failed")
            print(error)
        }

    }
}
