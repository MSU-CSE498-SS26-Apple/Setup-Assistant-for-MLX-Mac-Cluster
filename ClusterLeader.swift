//
//  ClusterLeader.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Network
import Foundation

final class ClusterLeader {

    // TCP server listening for connections.
    private let listener: NWListener
    
    // Invalid port error.
    enum ClusterLeaderError: Error {
        case invalidPort(UInt16)
    }

    //Constructor (defaults to port 5555).
    init(port: UInt16 = 5555) throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else {
            throw ClusterLeaderError.invalidPort(port)
        }

        self.listener = try NWListener(
            using: .tcp,
            on: endpointPort
        )
    }


    //Listens for new connections.
    func start() {
        
        //Output state info to user.
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                print("ClusterLeader listening on port \(self.listener.port!)")
            case .failed(let error):
                print("Leader failed:", error)
            default:
                break
            }
        }

        // Handler for when new peer connects.
        listener.newConnectionHandler = { connection in
            print("Incoming peer connection")

            // Accept the connection.
            connection.start(queue: .main)

            receiveJSON(from: connection) { json in
                guard let type = json["type"] as? String else { return }

                switch type {
                case "hello":
                    
                    //Extract info.
                    let hostname = json["hostname"] as? String ?? "unknown"
                    let nodeID = json["node_id"] as? String ?? "unknown"

                    print("HELLO from \(hostname) [\(nodeID)]")

                    //Send acknowledgement back.
                    sendJSON([
                        "type": "ack"
                    ], over: connection)

                default:
                    print("Unknown message:", json)
                }
            }
        }

        //Start listener.
        listener.start(queue: .main)
    }
}
