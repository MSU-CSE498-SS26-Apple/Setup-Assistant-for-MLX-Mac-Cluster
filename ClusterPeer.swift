//
//  ClusterPeer.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Foundation
import Network

final class ClusterPeer {

    private let connection: NWConnection
    private let nodeID: String
    private let hostname: String

    // Constructor.
    init(endpoint: NWEndpoint, nodeID: String) {
        
        // Create TCP connection with leader at given endpoint.
        self.connection = NWConnection(to: endpoint, using: .tcp)
        
        //Store unique ID.
        self.nodeID = nodeID
        
        //Get this device's name.
        self.hostname = Host.current().localizedName ?? "unknown"
    }
    
    // Handler to monitor connection.
    func handleStateUpdate(state: NWConnection.State) {
        print("Peer state:", state)
        
            switch state {
            case .ready:
                print("Connected to ClusterLeader")

                sendJSON([
                    "type": "hello",
                    "node_id": self.nodeID,
                    "hostname": self.hostname
                ], over: self.connection)

                // Start listening for messages from leader
                receiveJSON(from: self.connection) { json in
                    
                    guard let type = json["type"] as? String else { return }

                    if type == "ack" {
                        print("Received ACK from leader")
                    }
                }

            case .failed(let error):
                print("Peer failed:", error)

            default:
                break
            }

    }

    // Start connecting to leader.
    func start() {
        print("ClusterPeer starting")
        
        connection.stateUpdateHandler = handleStateUpdate
        connection.start(queue: .main)
    }
}
