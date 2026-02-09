//
//  DiscoveryViewController.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/30/26.
//


import SwiftUI
import Network

struct DiscoveryView: View {
    
    var isLeader: Bool = false
    
    @State private var discoveryService = DiscoveryService()
    
    
    @StateObject private var clusterState = ClusterState.shared
    
    
    @State private var statusText: String = "Not connected"
    @State private var leader: ClusterLeader?
    @State private var peer: ClusterPeer?
    
    var body: some View {
        VStack {
                
            Text(statusText)
                .font(.headline)
                .padding()
            
            if clusterState.totalPeers > 0 {
                HStack(alignment: .top, spacing: 18) {
                    
                    ForEach(clusterState.peers.indices, id: \.self) { index in
                        let peer = clusterState.peers[index]
                        let isLeader = peer["role"] as? String ?? "Unknown" == "leader"
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Image("mac-studio-2025")
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .shadow(color: isLeader ? .accentColor.opacity(0.5) : .black.opacity(0.33), radius: 40, y: 10)
                            
                                .padding(16)
                        
                            Text(peer["hostname"] as? String ?? "Unknown")
                                .font(.headline)
                            
                            isLeader ? Text("Leader").foregroundColor(.accentColor) : nil
                            
                            HStack{
                                Text("Chip")
                                    .font(.body)
                                Text(peer["chip_name"] as? String ?? "Unknown")
                                    .foregroundColor(.secondary)
                                    .font(.body)
                            }
                            
                            if let mem = peer["physical_memory"] as? UInt64 {
                                let gb = Double(mem) / 1_073_741_824
                                
                                HStack{
                                    Text("Memory")
                                        .font(.body)
                                    Text(String(format: "%.2f GB", gb))
                                        .foregroundColor(.secondary)
                                        .font(.body)
                                }
                            }
                            
                            
                            
                        }.frame(width: 140)
                    }
                }
                .padding(20)
            }
            
        }
        .onAppear {
            discoveryService.start()
            connect()
        }
    }
    
    init(isLeader: Bool = false) {
        self.isLeader = isLeader
        _discoveryService = State(wrappedValue: DiscoveryService(isLeader: isLeader))
    }
    
    func connect() {
        statusText = "Searching for cluster leader..."
        
        // Check if a leader already exists
        if let leader = discoveryService.devices.first(where: { $0.isLeader }) {
            statusText = "Joining cluster"
            startPeer(leader)
        } else {
            // No leader found - wait 2 seconds to see if one appears
            statusText = "Waiting for leader..."
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                if let leader = self.discoveryService.devices.first(where: { $0.isLeader }) {
                    self.statusText = "Joining cluster"
                    self.startPeer(leader)
                } else {
                    // Still no leader - become the leader
                    self.statusText = "No leader found. Becoming leader..."
                    self.startLeader()
                }
            }
        }
    }
    
    
    func startLeader() {
    
            discoveryService.becomeLeader()
            
            if discoveryService.listener == nil {
                discoveryService.start()
            }
            
            guard let listener = discoveryService.listener else {
                print("Listener not ready")
                return
            }
            let newLeader = ClusterLeader(
                nodeID: discoveryService.leaderID,
                listener: listener
            )
            
            self.leader = newLeader
            newLeader.start()

    }
        
    func startPeer(_ leader: Device) {
        let params = NWParameters.tcp
        //params.requiredInterfaceType = .wiredEthernet
        params.includePeerToPeer = true

        let connection = NWConnection(to: leader.endpoint, using: params)

        connection.stateUpdateHandler = { state in
            print("Peer resolve state:", state)

            switch state {
            case .ready:
                print("Service resolved, TCP ready")

                let newPeer = ClusterPeer(
                    connection: connection,
                    nodeID: UUID().uuidString
                )

                self.peer = newPeer
                newPeer.start()

            case .failed(let error):
                print("Peer resolve failed:", error)

            default:
                break
            }
        }

        connection.start(queue: .main)
    }

        
        
    }
    

