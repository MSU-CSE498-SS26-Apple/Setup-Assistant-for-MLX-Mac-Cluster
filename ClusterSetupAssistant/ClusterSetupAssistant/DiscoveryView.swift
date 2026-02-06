//
//  DiscoveryViewController.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/30/26.
//


import SwiftUI
import Network

struct DiscoveryView: View {

    @StateObject var deviceListener = DeviceListener()
    @StateObject var deviceBrowser = DeviceBrowser()
    @StateObject private var clusterState = ClusterState.shared


    @State private var statusText: String = "Not connected"
    @State private var leader: ClusterLeader?
    @State private var peer: ClusterPeer?



    var body: some View {
        VStack(spacing: 20) {

            Text(statusText)
                .font(.headline)

            Button("Connect to Cluster") {
                connect()
            }

            if !deviceBrowser.discoveredDevices.isEmpty {
                VStack {
                    Text("Discovered Leader")
                        .font(.subheadline)

                    ForEach(deviceBrowser.discoveredDevices) { device in
                        Text(device.name)
                            .font(.caption)
                    }
                }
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


    func connect() {
        statusText = "Searching for cluster leader..."
        deviceBrowser.start()

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if let leader = deviceBrowser.discoveredDevices.first {
                statusText = "Joining cluster"
                startPeer(leader)
            } else {
                statusText = "Creating new cluster"
                startLeader()
            }
        }
    }

    func startLeader() {
        deviceListener.start()

        do {
            let newLeader = try ClusterLeader()
            self.leader = newLeader
            newLeader.start()
        } catch {
            print("Failed to start leader:", error)
        }
    }

    func startPeer(_ device: DiscoveredDevice) {
        let newPeer = ClusterPeer(
            endpoint: device.endpoint,
            nodeID: UUID().uuidString
        )
        self.peer = newPeer
        newPeer.start()
    }

}

