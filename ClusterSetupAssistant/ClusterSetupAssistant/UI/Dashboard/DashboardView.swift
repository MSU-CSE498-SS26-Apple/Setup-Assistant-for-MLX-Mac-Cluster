//
//  DashboardView.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 2/9/26.
//

//
//  DashboardView.swift
//  Dashboard
//
//  Created by Paul Lin on 2/4/26.
//

import SwiftUI
import Network

enum NodeState {
    case notSetup
    case setupInProgress
    case ready
    case running

    var color: Color {
        switch self {
        case .notSetup: return .red
        case .setupInProgress: return .yellow
        case .ready: return .green
        case .running: return .blue
        }
    }

    var statusText: String {
        switch self {
        case .notSetup: return "Not Setup"
        case .setupInProgress: return "Setup In Progress"
        case .ready: return "Ready"
        case .running: return "Running"
        }
    }

    var jobText: String {
        switch self {
        case .notSetup: return ""
        case .setupInProgress: return ""
        case .ready: return "No Job Running on Cluster"
        case .running: return "Qwen/Qwen-3b-Instruct-2507"
        }
    }
}

struct DashboardView: View {
    @Environment(Devices.self) private var devices: Devices

    @State private var discoveryService = DiscoveryService()
    @State private var hasStartedDiscovery = false
    @State private var showGraph = false
    @State private var localNodeID = UUID().uuidString
//    @StateObject private var clusterState = ClusterState.shared

    @Environment(AreNodesFound.self) private var areNodesFound
    @Environment(LeaderHolder.self) private var leaderHolder


    @State private var leader: ClusterLeader?
    @State private var peer: ClusterPeer?
    @State private var statusText: String = "Not connected"
    
    @Environment(\.openWindow) private var openWindow
    
    @State var nodeState: NodeState = .running

    var isSetup: Bool {
        nodeState != .notSetup && nodeState != .setupInProgress
    }

    @State private var isHovering = false
    
    var body: some View {
        VStack {
            VStack (spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack (spacing: 6) {
                        Text("Cluster")
                            .font(.body)
                            .bold()

                        Spacer()

                        Text(nodeState.statusText)
                            .font(.callout)
                            .foregroundColor(.gray)

                        Circle()
                            .fill(nodeState.color)
                            .frame(width: 6, height: 6)
                    }

                    Text("Available Memory: 497/640 GB")
                        .font(.callout)
                        .foregroundColor(.gray)
                }
                .padding(.vertical, 10)
                .frame(height: 40)


                if isSetup {
                    Divider()

                    HStack {
                        Text(nodeState.jobText)
                            .font(.callout)
                            .foregroundColor(.gray)
                        Spacer()
                    }
                }
                
                Divider()

                Button(action: {
                    self.startLeader()
                    // Add new data
                    nodeState = .setupInProgress
                    openWindow(id: "setup")
                }) {
                    HStack {
                        Text(isSetup ? "Cluster Settings..." : "Setup Cluster…")
                        Spacer()
                    }
                        .frame(width: 260, height: 15)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)

                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isHovering ? Color.gray.opacity(0.15) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHovering = hovering
                }
            }
            .frame(width: 260, height: isSetup ? 110 : 85)
        }
        .frame(width: 290, height: isSetup ? 120 : 95)
//        .frame(width: 290 * 4, height: isSetup ? 120 * 4: 95)
//        .scaleEffect(4.0)
        .onAppear {
            startIfNeeded()
        }
        .onChange(of: areNodesFound.b) {
            print("hi")
            if let temp = leader {
                temp.createIP()
            }
        }
    }
    
    
    func startIfNeeded() {
        guard !hasStartedDiscovery else { return }
        hasStartedDiscovery = true

        discoveryService.start()
        connect()
    }

    func connect() {
        statusText = "Searching for cluster leader..."

        // Try immediately
        if let leaderDevice = discoveryService.devices.first(where: { $0.isLeader }) {
            startPeer(leaderDevice)
            return
        }

//        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
//            if let leaderDevice = discoveryService.devices.first(where: { $0.isLeader }) {
//                self.startPeer(leaderDevice)
//            } else {
//                self.startLeader()
//            }
//        }
    }

    func startLeader() {

        statusText = "No leader found. Becoming leader..."

        if leader != nil {
            return
        }
        discoveryService.becomeLeader()

        guard let listener = discoveryService.listener else {
            print("Listener not ready")
            return
        }


        let newLeader = ClusterLeader(
            nodeID: localNodeID,
            listener: listener,
            devices: devices
        )
        
        leader = newLeader
        leaderHolder.leader = newLeader
        newLeader.start()

        let selfInfo: [String: Any] = [
            "role": "leader",
            "node_id": discoveryService.leaderID,
            "hostname": String(Host.current().localizedName ?? "This Mac"),
            "chip_name": SystemInfo.chipName,
            "physical_memory": ProcessInfo.processInfo.physicalMemory
        ]
        
        leader!.name = String(Host.current().localizedName ?? "This Mac")

//        ClusterState.shared.update(from: [
//            "total_peers": 1,
//            "peers": [selfInfo]
//        ])
        

        devices.devices.append(.init(name: Host.current().localizedName ?? "This Mac", image: "mac-studio-2025", tbConnections: extract_tb_data(), ifaceMap: extract_interface()))
    }



    func startPeer(_ leaderDevice: Device) {

        
        if leaderDevice.id == discoveryService.leaderID {
               print("Skipping self-connection (same leader ID)")
               return
           }

           if leaderDevice.name == Host.current().localizedName {
               print("Skipping self-connection (same hostname)")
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
                    nodeID: localNodeID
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
    
//    private func buildGraphAndContinue() {
//            do {
//                let peers = ClusterState.shared.peers
//
//                let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
//                let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)
//
//                let graph = try FinalGraph.buildGraph(
//                    nodes: nodes,
//                    tbHosts: tbHosts
//                )
//
//                GraphState.shared.update(graph: graph)
//                showGraph = true
//
//            } catch {
//                GraphState.shared.fail(error)
//                showGraph = true
//            }
//        }

}
