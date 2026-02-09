//
//  IntroView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is the main screen for node discovery and where everything dynamic happens.
//  All events and popups are scripted and activated via buttons for now. 
//

import SwiftUI
import Network

struct MainView: View {

    @State private var discoveryService = DiscoveryService()
    @State private var hasStartedDiscovery = false
    @State private var showGraph = false
    @StateObject private var clusterState = ClusterState.shared



    @State private var leader: ClusterLeader?
    @State private var peer: ClusterPeer?
    @State private var statusText: String = "Not connected"

    var body: some View {
        NavigationSplitView {
            List {
                Label("Overview", systemImage: "square.grid.2x2")
            }
            .navigationTitle("View Clusters")
        } detail: {
            NavigationStack {
                ZStack {
                    DiscoveryView(statusText: $statusText)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Continue") {
                            buildGraphAndContinue()
                        }
                    }
                }
                .onAppear {
                    startIfNeeded()
                }
                .navigationDestination(isPresented: $showGraph) {
                    GraphScreen()
                }
            }
        }
    }

    private func startIfNeeded() {
        guard !hasStartedDiscovery else { return }
        hasStartedDiscovery = true

        discoveryService.start()
        connect()
    }

    private func connect() {
        statusText = "Searching for cluster leader..."

        // Try immediately
        if let leaderDevice = discoveryService.devices.first(where: { $0.isLeader }) {
            startPeer(leaderDevice)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if let leaderDevice = discoveryService.devices.first(where: { $0.isLeader }) {
                self.startPeer(leaderDevice)
            } else {
                self.startLeader()
            }
        }
    }

    private func startLeader() {
        statusText = "No leader found. Becoming leader..."

        discoveryService.becomeLeader()

        guard let listener = discoveryService.listener else {
            print("Listener not ready")
            return
        }

        let newLeader = ClusterLeader(
            nodeID: discoveryService.leaderID,
            listener: listener
        )

        leader = newLeader
        newLeader.start()

        let selfInfo: [String: Any] = [
            "role": "leader",
            "node_id": discoveryService.leaderID,
            "hostname": Host.current().localizedName ?? "This Mac",
            "chip_name": SystemInfo.chipName,
            "physical_memory": ProcessInfo.processInfo.physicalMemory
        ]

        ClusterState.shared.update(from: [
            "total_peers": 1,
            "peers": [selfInfo]
        ])
        
        statusText = "Leader ready - waiting for peers"
        
    }

    private func startPeer(_ leaderDevice: Device) {

        if leaderDevice.id == discoveryService.leaderID {
            return
        }

        statusText = "Joining cluster..."

        let params = NWParameters.tcp
        params.includePeerToPeer = true

        let connection = NWConnection(to: leaderDevice.endpoint, using: params)

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                print("Peer TCP ready")

                let newPeer = ClusterPeer(
                    connection: connection,
                    nodeID: self.discoveryService.leaderID
                )

                self.peer = newPeer
                newPeer.start()

            case .failed(let error):
                print("Peer connection failed:", error)

            default:
                break
            }
        }

        connection.start(queue: .main)
    }
    
    private func buildGraphAndContinue() {
        do {
            let peers = ClusterState.shared.peers

            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
            let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)

            let graph = try FinalGraph.buildGraph(
                nodes: nodes,
                tbHosts: tbHosts
            )

            GraphState.shared.update(graph: graph)
            showGraph = true

        } catch {
            GraphState.shared.fail(error)
            showGraph = true
        }
    }

}
