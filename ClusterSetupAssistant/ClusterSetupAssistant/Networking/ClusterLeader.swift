//
//  ClusterLeader.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Network
import Foundation

final class ClusterLeader {
    
    let serviceType: String = "_csa._tcp"


    // TCP server listening for connections.
    private let listener: NWListener
    
    // Store connection and peer info
    private var connectedPeers: [(connection: NWConnection?, info: [String: Any])] = []
    
    // Wait for peers
    private var readyPeers = Set<String>()

    
    // Invalid port error.
    enum ClusterLeaderError: Error {
        case invalidPort(UInt16)
    }

    //Constructor (defaults to port 5555).
    init(port: UInt16 = 5555) throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else {
            throw ClusterLeaderError.invalidPort(port)
        }
        
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wiredEthernet
        params.includePeerToPeer = true

        self.listener = try NWListener(
            using: params,
            on: endpointPort
        )
        
        self.listener.service = NWListener.Service(
            name: Host.current().localizedName ?? "ClusterLeader",
            type: serviceType,
            domain: nil
        )

    }


    //Listens for new connections.
    func start() {
        
        //Output state info to user.
        registerSelf()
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
                    
                    guard let id = json["node_id"] as? String else { return }

                       guard !self.connectedPeers.contains(where: {
                           $0.info["node_id"] as? String == id
                       }) else {
                           print("Duplicate peer ignored:", id)
                           return
                       }
                    
                    var deviceInfo = json
                    deviceInfo.removeValue(forKey: "type")
                    
                    // Store peer info
                    self.connectedPeers.append((connection: connection, info: deviceInfo))
                    
                    // Print device info
                    self.printDeviceInfo(json)

                    //Send acknowledgement back
                    sendJSON([
                        "type": "ack",
                        "cluster_size": self.connectedPeers.count
                    ], over: connection)
                  
                    self.broadcastClusterState()
                
                case "peer_ready":
                    if let id = json["node_id"] as? String {
                        print("Peer ready:", id)
                        self.readyPeers.insert(id)
                        self.maybeBroadcastGraph()
                    }
                    
                default:
                    print("Unknown message:", json)
                }
            }
        }

        //Start listener.
        listener.start(queue: .main)
    }
    
    // Broadcast cluster state to all connected peers
        private func broadcastClusterState() {
            let clusterData: [String: Any] = [
                "type": "cluster_update",
                "total_peers": connectedPeers.count,
                "peers": connectedPeers.map { $0.info }
            ]
            
            print("\nBroadcasting cluster state to \(connectedPeers.count) peers")
            
            for (connection, _) in connectedPeers {
                guard let connection = connection else { continue }
                sendJSON(clusterData, over: connection)
            }

            ClusterState.shared.update(from: clusterData)

        }


    // Print device information
    private func printDeviceInfo(_ json: [String: Any]) {
        print("\n Device Connected:")
        print("  Node ID: \(json["node_id"] ?? "unknown")")
        print("  Hostname: \(json["hostname"] ?? "unknown")")
        
        if let deviceName = json["device_name"] as? String {
            print("  Device Name: \(deviceName)")
        }
        
        if let deviceModel = json["device_model"] as? String {
            print("  Device Model: \(deviceModel)")
        }
        
        if let systemName = json["system_name"] as? String {
            print("  System Name: \(systemName)")
        }
        
        if let systemVersion = json["system_version"] as? String {
            print("  System Version: \(systemVersion)")
        }
        
        if let osVersion = json["os_version"] as? String {
            print("  OS Version: \(osVersion)")
        }
        
        if let memory = json["physical_memory"] as? UInt64 {
            let memoryGB = Double(memory) / 1_073_741_824.0
            print("  Physical Memory: \(String(format: "%.2f", memoryGB)) GB")
        }
        
        if let ipAddresses = json["ip_addresses"] as? [String], !ipAddresses.isEmpty {
            print("  IP Addresses: \(ipAddresses.joined(separator: ", "))")
        }
        
        print("\n Total devices in cluster: \(connectedPeers.count)\n")
    }
    
    private func registerSelf() {
        let processInfo = ProcessInfo.processInfo


        let selfInfo: [String: Any] = [
            "node_id": UUID().uuidString,
            "hostname": Host.current().localizedName ?? "Leader",
            "os_version": processInfo.operatingSystemVersionString,
            "physical_memory": processInfo.physicalMemory,
            "ip_addresses": [],
            "role": "leader",
            "is_self": true

        ]

        connectedPeers.append((connection: nil, info: selfInfo))
    }


    // Get current cluster status
    func getClusterStatus() -> [String: Any] {
        return [
            "total_peers": connectedPeers.count,
            "peers": connectedPeers
        ]
    }
    
    private func buildAndBroadcastGraph() {
        let peers = connectedPeers.map { $0.info }

        let hosts = TCPGraphAdapter.makeHostInfos(from: peers)
        let tbHosts = TCPGraphAdapter.makeStubTBHosts(from: hosts)

        do {
            let graph = try FinalGraph.buildGraph(nodes: hosts, tbHosts: tbHosts)

            let graphJSON: [String: Any] = GraphExport.toDict(graph)
                .merging(["type": "graph_update"]) { $1 }

            for (connection, _) in connectedPeers {
                guard let connection else { continue }
                sendJSON(graphJSON, over: connection)
            }

            GraphDecoder.decodeAndApply(graphJSON)

        } catch {
            print("Graph build failed:", error)
            GraphState.shared.fail(error)
        }
    }
    
    private func maybeBroadcastGraph() {
        let expectedPeers = connectedPeers
            .filter { $0.info["role"] as? String != "leader" }
            .compactMap { $0.info["node_id"] as? String }

        guard readyPeers.count >= expectedPeers.count else {
            print("Waiting for peers to be ready")
            return
        }

        print("All peers ready — building graph")
        buildAndBroadcastGraph()
    }


}

