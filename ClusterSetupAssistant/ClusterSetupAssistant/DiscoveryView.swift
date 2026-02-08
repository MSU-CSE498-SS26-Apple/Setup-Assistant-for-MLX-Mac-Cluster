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
            VStack(spacing: 20) {
                
                Text(statusText)
                    .font(.headline)
                
                Button("Connect to Cluster") {
                    connect()
                }
                
                let leaders = discoveryService.devices.filter { $0.isLeader }
                if !leaders.isEmpty {
                    VStack {
                        Text("Discovered Leader")
                            .font(.subheadline)
                        
                        ForEach(leaders) { device in
                            Text(device.name)
                                .font(.caption)
                        }
                    }
                } else if !discoveryService.devices.isEmpty {
                    Text("Found \(discoveryService.devices.count) device(s) but none are leaders")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
            .padding()
            
            if clusterState.totalPeers > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    
                    Text("Cluster Devices (\(clusterState.totalPeers))")
                        .font(.headline)
                    
                    ForEach(clusterState.peers.indices, id: \.self) { index in
                        let peer = clusterState.peers[index]
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(peer["hostname"] as? String ?? "Unknown")
                                .font(.subheadline)
                                .bold()
                            
                            if let os = peer["os_version"] as? String {
                                Text("OS: \(os)")
                            }
                            
                            if let mem = peer["physical_memory"] as? UInt64 {
                                let gb = Double(mem) / 1_073_741_824
                                Text(String(format: "Memory: %.2f GB", gb))
                            }
                            
                            if let ips = peer["ip_addresses"] as? [String] {
                                Text("IP: \(ips.joined(separator: ", "))")
                            }
                        }
                        .padding(8)
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(8)
                    }
                }
            }
            
        }
        .onAppear {
            discoveryService.start()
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
    

