//
//  ClusterMonitorView.swift
//  ClusterSetupAssistant
//
//  Created by Madhur Varshney on 3/21/26.
//

import SwiftUI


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

    // History arrays from cluster state
    var gpuHistory: [TelemetryPoint] = []
    var bandwidthHistory: [TelemetryPoint] = []
}

// Row element for the info cards
struct StatRow: View {
    let title: String
    let value: String
    let isWarning: Bool
    
    init(title: String, value: String, isWarning: Bool = false) {
        self.title = title
        self.value = value
        self.isWarning = isWarning
    }
    
    var body: some View {
        HStack {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .bold()
                .monospacedDigit()
                .foregroundColor(isWarning ? .red : .primary)
        }
        .font(.title3)
    }
}

// The sub-view that's going to show the info for each node
struct NodeCardView: View {
    let node: ClusterNode

    let throughput: ThroughputMonitor
    let thermals: ThermalMonitor
    let memoryStats: MemoryMonitor
    let gpuStats: GPUMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Text(node.name)
                    .font(.title2)
                    .bold()
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    if node.isLeader {
                        Text("Leader")
                            .font(.caption).bold()
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.blue.opacity(0.3))
                            .cornerRadius(6)
                    }
                    if node.isLocal {
                        Text("This Mac")
                            .font(.caption).bold()
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.green.opacity(0.3))
                            .cornerRadius(6)
                    }
                }
            }
            
            Divider().background(Color.primary.opacity(0.2))

            VStack(spacing: 12) {
                StatRow(title: "GPU", value: node.isLocal ? gpuStats.gpuString : node.gpuString)

                TelemetryChart(data: node.gpuHistory, color: .blue)
                    .frame(height: 60)

                Divider().background(Color.primary.opacity(0.2))

                StatRow(title: "Memory", value: node.isLocal ? memoryStats.memoryUsageString : node.memString)
                StatRow(title: "Memory Bandwidth", value: node.isLocal ? memoryStats.bandwidthPercentString : node.bandwidthString)

                TelemetryChart(data: node.bandwidthHistory, color: .purple)
                    .frame(height: 60)
                
                Divider().background(Color.primary.opacity(0.2))

                let tempWarning = node.isLocal ? (thermals.thermalState == .serious || thermals.thermalState == .critical) : node.thermalIsWarning
                StatRow(title: "Temp", value: node.isLocal ? thermals.thermalStateString : node.thermalString, isWarning: tempWarning)
                
                StatRow(title: "Send", value: node.isLocal ? throughput.sendRateString : node.sendRateString)
                StatRow(title: "Receive", value: node.isLocal ? throughput.receiveRateString : node.receiveRateString)
            }
        }
        .padding(20)
        // .background(Color.gray.opacity(0.08))
        // .cornerRadius(8)
        .glassEffectWithFallback(radius: 16)
        
    }
}

struct ClusterMonitorView: View {
    @ObservedObject private var clusterState = ClusterState.shared
    
    // Telemetry singletons
    @State private var throughput = ThroughputMonitor.shared
    @State private var thermals = ThermalMonitor.shared
    @State private var memoryStats = MemoryMonitor.shared
    @State private var gpuStats = GPUMonitor.shared
    
    @Environment(\.dismiss) private var dismiss
    
    let columns = [
            GridItem(.adaptive(minimum: 260, maximum: 320), spacing: 24)
        ]
    
    // This segment grabs the data for all the nodes
    var clusterNodes: [ClusterNode] {
        var nodes: [ClusterNode] = []
        let localName = Host.current().localizedName ?? "This Mac"

        // For when there's just one device
        if clusterState.peers.isEmpty {
            nodes.append(ClusterNode(id: clusterState.localNodeID ?? UUID().uuidString, name: localName, isLeader: clusterState.isLeader, isLocal: true))
            return nodes
        }

        for peerDict in clusterState.peers {
            let id = peerDict["node_id"] as? String ?? UUID().uuidString
            let isLocal = id == clusterState.localNodeID

            // Only show nodes connected via Thunderbolt (so the WiFi discovery devices don't get shown)
            let tbPorts = peerDict["tb_ports"] as? [[String: Any]] ?? []
            if !isLocal && tbPorts.isEmpty {
                continue
            }

            let name = peerDict["device_name"] as? String ?? peerDict["hostname"] as? String ?? "Node"
            let isLeader = (peerDict["role"] as? String) == "leader" || id == clusterState.leaderNodeID

            let telemetry = peerDict["telemetry"] as? [String: Any] ?? [:]

            let history = clusterState.telemetryHistory[id] ?? [:]
            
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
                receiveRateString: telemetry["receive_rate"] as? String ?? "0 KB/s",
                gpuHistory: history["gpu"] ?? [],
                bandwidthHistory: history["bw"] ?? []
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
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Cluster Health Status")
                        .font(.largeTitle)
                        .bold()
                        .padding(.horizontal)
                        .padding(.top, 20)
                    
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(clusterNodes) { node in
                            NodeCardView(
                                node: node,
                                throughput: throughput,
                                thermals: thermals,
                                memoryStats: memoryStats,
                                gpuStats: gpuStats
                            )
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, 40)
            }

            HStack {
                Button(action: { dismiss() }) {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("Back")
                    }
                    .frame(width: 100, height: 25)
                }
                .controlSize(.large)
                .foregroundColor(.blue)

                Spacer()
            }
            .frame(height: 48)
            .padding(.horizontal, 32)
            .padding(.bottom, 6)
        }
        .navigationBarBackButtonHidden(true)
    }
}
