////
////  DiscoveryViewController.swift
////  ClusterSetupAssistant
////
////  Created by Marco Antonio de Oliveira Batista on 1/30/26.
////
//
//import SwiftUI
//
//struct DiscoveryView: View {
//
//    @ObservedObject private var clusterState = ClusterState.shared
//    @Binding var statusText: String
//
//    var body: some View {
//        VStack {
//            Text(statusText)
//                .font(.headline)
//                .padding()
//
//            if clusterState.totalPeers > 0 {
//                HStack(alignment: .top, spacing: 18) {
//                    ForEach(clusterState.peers.indices, id: \.self) { index in
//                        let peer = clusterState.peers[index]
//                        let isLeader = (peer["role"] as? String) == "leader"
//
//                        VStack(alignment: .leading, spacing: 6) {
//                            Image("mac-studio-2025")
//                                .resizable()
//                                .aspectRatio(contentMode: .fit)
//                                .shadow(
//                                    color: isLeader
//                                        ? .accentColor.opacity(0.5)
//                                        : .black.opacity(0.3),
//                                    radius: 40,
//                                    y: 10
//                                )
//                                .padding(16)
//
//                            Text(peer["hostname"] as? String ?? "Unknown")
//                                .font(.headline)
//
//                            if isLeader {
//                                Text("Leader")
//                                    .foregroundColor(.accentColor)
//                            }
//
//                            HStack {
//                                Text("Chip")
//                                Text(peer["chip_name"] as? String ?? "Unknown")
//                                    .foregroundColor(.secondary)
//                            }
//
//                            if let mem = peer["physical_memory"] as? UInt64 {
//                                let gb = Double(mem) / 1_073_741_824
//                                HStack {
//                                    Text("Memory")
//                                    Text(String(format: "%.2f GB", gb))
//                                        .foregroundColor(.secondary)
//                                }
//                            }
//                        }
//                        .frame(width: 140)
//                    }
//                }
//                .padding(20)
//            } else {
//                Text("No devices connected yet")
//                    .foregroundColor(.secondary)
//                    .padding()
//            }
//        }
//    }
//}
