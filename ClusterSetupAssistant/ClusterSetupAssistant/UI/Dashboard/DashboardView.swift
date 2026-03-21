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

// A struct to hold the info for each node
struct ClusterNode: Identifiable {
    let id: String
    let name: String
    let isLeader: Bool
    let isLocal: Bool
    
    // Data from telemetry broadcast
    var gpuString: String = "0%"
    var memString: String = "0.0 GB"
    var bandwidthString: String = "0%"
    var thermalString: String = "Stable"
    var thermalIsWarning: Bool = false
    var sendRateString: String = "0 KB/s"
    var receiveRateString: String = "0 KB/s"
}

// The sub-view that's going to show the info for each node
struct NodeInfoSection: View {
    let node: ClusterNode

    let throughput: ThroughputMonitor
    let thermals: ThermalMonitor
    let memoryStats: MemoryMonitor
    let gpuStats: GPUMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(node.name)
                    .font(.subheadline)
                    .bold()

                if node.isLeader {
                    Text("Leader")
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.2))
                        .cornerRadius(4)
                }

                if node.isLocal {
                    Text("This Mac")
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.2))
                        .cornerRadius(4)
                }
                Spacer()
            }

            // Throughput stuff
            HStack {
                Text("Send rate: \(node.isLocal ? throughput.sendRateString : node.sendRateString),")
                Text("Receive rate: \(node.isLocal ? throughput.receiveRateString : node.receiveRateString)")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
            .monospacedDigit()

            // Rest of the telemetry data
            HStack(spacing: 12) {
                Text("GPU: \(node.isLocal ? gpuStats.gpuString : node.gpuString)")
                Text("Memory: \(node.isLocal ? memoryStats.memoryUsageString : node.memString)")
                Text("Bandwidth: \(node.isLocal ? memoryStats.bandwidthPercentString : node.bandwidthString)")

                if node.isLocal {
                    Text("Temp: \(thermals.thermalStateString)")
                        .foregroundColor(thermals.thermalState == .serious || thermals.thermalState == .critical ? .red : .secondary)
                } else {
                    Text("Temp: \(node.thermalString)")
                        .foregroundColor(node.thermalIsWarning ? .red : .secondary)
                }
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.gray.opacity(0.08))
        .cornerRadius(8)
    }
}

struct DashboardView: View {
    @Environment(Devices.self) private var devices: Devices
    @Environment(DiscoveryService.self) private var discoveryService: DiscoveryService
    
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
    
    @ObservedObject private var clusterState = ClusterState.shared

    var isSetup: Bool {
        nodeState != .notSetup && nodeState != .setupInProgress
    }

    @State private var isHovering = false

    // For the throughput monitor
    @State private var throughput = ThroughputMonitor.shared
    @State private var thermals = ThermalMonitor.shared
    @State private var memoryStats = MemoryMonitor.shared
    @State private var gpuStats = GPUMonitor.shared

    // This segment grabs the data for all the nodes
    var clusterNodes: [ClusterNode] {
        var nodes: [ClusterNode] = []
        let localName = Host.current().localizedName ?? "This Mac"

        // For when there's just one device
        if clusterState.peers.isEmpty {
            nodes.append(ClusterNode(id: localNodeID, name: localName, isLeader: clusterState.isLeader, isLocal: true))
            return nodes
        }

        for peerDict in clusterState.peers {
            let id = peerDict["node_id"] as? String ?? UUID().uuidString
            let isLocal = id == clusterState.localNodeID || id == self.localNodeID

            // Only show nodes connected via Thunderbolt (so the WiFi discovery devices don't get shown)
            let tbPorts = peerDict["tb_ports"] as? [[String: Any]] ?? []
            if !isLocal && tbPorts.isEmpty { 
                continue 
            }

            let name = peerDict["device_name"] as? String ?? peerDict["hostname"] as? String ?? "Node"
            let isLeader = (peerDict["role"] as? String) == "leader" || id == clusterState.leaderNodeID

            let telemetry = peerDict["telemetry"] as? [String: Any] ?? [:]

            nodes.append(ClusterNode(
                id: id, 
                name: name, 
                isLeader: isLeader, 
                isLocal: isLocal,
                gpuString: telemetry["gpu"] as? String ?? "0%",
                memString: telemetry["mem"] as? String ?? "0.0 GB",
                bandwidthString: telemetry["bw"] as? String ?? "0%",
                thermalString: telemetry["thermals"] as? String ?? "Stable",
                thermalIsWarning: telemetry["thermal_warning"] as? Bool ?? false,
                sendRateString: telemetry["send_rate"] as? String ?? "0 KB/s",
                receiveRateString: telemetry["receive_rate"] as? String ?? "0 KB/s"
            ))
        }

        // Custom sort to ensure two this: the leader should be at the top, and the order should be the same on each device's dashboard
        nodes.sort { a, b in
            if a.isLeader != b.isLeader {
                return a.isLeader 
            }
            return a.id < b.id
        }

        return nodes
    }
    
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
                            .foregroundColor(.secondary)

                        Circle()
                            .fill(nodeState.color)
                            .frame(width: 6, height: 6)
                    }

                    Text("Total Memory: \(clusterState.totalMemory) GB")
                        .font(.callout)
                        .foregroundColor(.secondary)

                    // New cluster health monitor, making it scrollable so it doesn't take too much space vertically (subject to change)
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(clusterNodes) { node in
                                NodeInfoSection(node: node, throughput: throughput, thermals: thermals, memoryStats: memoryStats, gpuStats: gpuStats)
                            }
                        }
                    }
                    .frame(maxHeight: 250)

                }
                .padding(.vertical, 10)


                if isSetup {
                    Divider()

                    HStack {
                        Text(nodeState.jobText)
                            .font(.callout)
                            .foregroundColor(.secondary)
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
            .frame(width: 260)
            .padding(.bottom, 10)
        }
        .frame(width: 290)
//        .frame(width: 290 * 4, height: isSetup ? 120 * 4: 95)
//        .scaleEffect(4.0)
        .onAppear {
            startIfNeeded()
            throughput.startMonitor()
            thermals.startMonitor()
            memoryStats.startMonitor()
            gpuStats.startMonitor()
        }
        .onChange(of: discoveryService.devices) { _, newDevices in
            guard peer == nil, leader == nil else { return }
            if let leaderDevice = newDevices.first(where: { $0.isLeader }) {
                startPeer(leaderDevice)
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

    // UNCOMMENT BLOCK BELOW IF THIS STARTLEADER DOESN'T WORK
    func startLeader() {
        // if we're already connected as a peer, don't become a leader
        guard !ClusterState.shared.isConnectedAsPeer else {
            print("[DashboardView] Already a peer — skipping startLeader, just opening window")
            return
        }

        statusText = "No leader found. Becoming leader..."
        guard leader == nil else { return }

        let newLeader = ClusterLeader(nodeID: localNodeID, devices: devices)
        leader = newLeader
        leaderHolder.leader = newLeader
        discoveryService.leader = newLeader

        discoveryService.becomeLeader(
            onConnection: { connection in
                newLeader.handleIncomingConnection(connection)
            },
            onReady: {
                newLeader.start()
                newLeader.name = Host.current().localizedName ?? "This Mac"
            }
        )
    }
    // UNCOMMENT BLOCK BELOW IF THIS STARTLEADER DOESN'T WORK
    
//    func startLeader() {
//        statusText = "No leader found. Becoming leader..."
//        guard leader == nil else { return }
//
//        let newLeader = ClusterLeader(nodeID: localNodeID, devices: devices)
//        leader = newLeader
//        leaderHolder.leader = newLeader
//
//        discoveryService.becomeLeader(
//            onConnection: { connection in
//                newLeader.handleIncomingConnection(connection)
//            },
//            onReady: {
//                newLeader.start()
//                newLeader.name = Host.current().localizedName ?? "This Mac"
//            }
//        )
//    }


    func startPeer(_ leaderDevice: Device) {

        
        if leaderDevice.id == discoveryService.leaderID {
               print("Skipping self-connection (same leader ID)")
               return
           }

           if leaderDevice.name == Host.current().localizedName {
               print("Skipping self-connection (same hostname)")
               return
           }
        
        // set immediately so we know we're a peer as soon as we try to connect
        DispatchQueue.main.async {
            ClusterState.shared.isConnectedAsPeer = true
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
                self.peer = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    guard self.leader == nil else { return }
                    if let leaderDevice = self.discoveryService.devices.first(where: { $0.isLeader }) {
                        print("[Peer] Reconnecting to leader...")
                        self.startPeer(leaderDevice)
                    } else {
                        print("[Peer] No leader found after failure — will retry via onChange")
                    }
                }
                
            case .cancelled:
                self.peer = nil

            default:
                break
            }
        }

        connection.start(queue: .main)
    }

}
