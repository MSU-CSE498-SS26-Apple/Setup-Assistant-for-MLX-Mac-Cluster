//
//  DaemonMain.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Foundation
import Network

@main
struct DaemonMain {

    static func main() {
        // Create a unique ID for this node.
        let nodeID = UUID().uuidString

        // Determine role.
        let isLeader = CommandLine.arguments.contains("--leader")

        // Local TCP endpoint used by peers to connect to the leader.
        let endpoint = NWEndpoint.hostPort(
            host: .ipv4(IPv4Address("127.0.0.1")!),
            port: 5555
        )

        if isLeader {
            startLeader()
        } else {
            startPeer(endpoint: endpoint, nodeID: nodeID)
        }

        // Keep the daemon alive.
        RunLoop.main.run()
    }

    //Function to start leader.
    private static func startLeader() {
        do {
            let leader = try ClusterLeader()
            leader.start()
        } catch {
            print("Failed to start ClusterLeader:", error)
        }
    }

    //Function to start peer.
    private static func startPeer(endpoint: NWEndpoint, nodeID: String) {
        let peer = ClusterPeer(endpoint: endpoint, nodeID: nodeID)
        peer.start()
    }
}
