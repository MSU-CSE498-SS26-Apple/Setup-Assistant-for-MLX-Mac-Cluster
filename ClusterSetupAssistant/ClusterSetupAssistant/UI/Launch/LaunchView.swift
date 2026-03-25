//
//  LaunchView.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/12/26.
//

import SwiftUI
import UniformTypeIdentifiers

struct LaunchView: View {

    @Environment(AreNodesFound.self) private var areNodesFound
    @Environment(LeaderHolder.self) private var leaderHolder

    @State private var selectedFolderURL: URL?
    @State private var showFileImporter = false
    
    // stuff for UI error + status (DELETE IF DOESN'T WORK)
    @State private var showLaunchError = false
    @State private var launchErrorMessage = ""
    @State private var lastStatusLine: String = ""
    // DELETE BLOCK IF NO WORK

    var body: some View {
        VStack(spacing: 30) {

            Text("Ready to Launch MLX Job")
                .font(.largeTitle)
                .bold()

            Text("Select a folder containing your Python job (must include main.py).")
                .foregroundColor(.secondary)

            //  Upload Button
            Button {
                showFileImporter = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.badge.plus")
                        .font(.title2)

                    Text("Select Job Folder")
                        .font(.headline)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.accentColor.opacity(0.15))
                )
            }
            .buttonStyle(.plain)

            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        if url.startAccessingSecurityScopedResource() {
                            let mainPy = url.appendingPathComponent("main.py")
                            guard FileManager.default.fileExists(atPath: mainPy.path) else {
                                url.stopAccessingSecurityScopedResource()
                                launchErrorMessage = "The selected folder does not contain a main.py file."
                                showLaunchError = true
                                print("No main.py found in selected folder")
                                return
                            }
                            selectedFolderURL = url
                            print("Selected folder:", url.lastPathComponent)
                        } else {
//                            print("Failed to access security scoped resource")
                            // DELETE IF NO WORK AND UNCOMMENT LINE ABOVE
                            launchErrorMessage = "Failed to access the selected folder. Try copying it somewhere like Desktop and selecting again."
                            showLaunchError = true
                            print("Failed to access security scoped resource")
                            // DELETE IF NO WORK
                        }
                    }
                case .failure(let error):
//                    print("File selection failed:", error)
                    // DELETE IF NO WORK AND UNCOMMENT LINE ABOVE
                    launchErrorMessage = "File selection failed: \(error.localizedDescription)"
                    showLaunchError = true
                    print("File selection failed:", error)
                    // DELETE IF NO WORK
                }
            }
            
            if let url = selectedFolderURL {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)

                    Text(url.lastPathComponent)
                        .font(.subheadline)
                        .fontWeight(.medium)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.green.opacity(0.12))
                )
            }
            
            // DELETE IF ERROR LOGGING DOESN'T WORK
            if !lastStatusLine.isEmpty {
                Text(lastStatusLine)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.top, 6)
            }
            // DELETE IF ERROR LOGGING DOESN'T WORK



            // Launch Button
            Button {
                guard let leader = leaderHolder.leader else {
                    // DELETE IF NO WORK
                    launchErrorMessage = "No leader available. Go back to discovery and make sure a leader is selected."
                    showLaunchError = true
                    // DELETE IF NO WORK
                    
                    print("No leader available")
                    return
                }

                guard let folderURL = selectedFolderURL else {
                    // DELETE IF NO WORK
                    launchErrorMessage = "No folder selected."
                    showLaunchError = true
                    // DELETE IF NO WORK

                    print("No folder selected")
                    return
                }

                Task {
                      await leader.launchCluster(folderURL: folderURL)
                  }



            } label: {
                Text("Launch Job")
                    .frame(width: 200, height: 35)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedScriptURL == nil)
            
            NavigationLink(destination: ClusterMonitorView()) {
                Label("View Cluster Status", systemImage: "server.rack")
            }

        }
        .frame(width: 700, height: 500)
        
        // DELETE IF ERROR LOGGING DOESN'T WORK
        .alert("MLX Launch", isPresented: $showLaunchError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(launchErrorMessage)
        }
        .onReceive(NotificationCenter.default.publisher(for: .mlxLaunchError)) { note in
            let nodeID = note.userInfo?["nodeID"] as? String ?? "unknown"
            let msg = note.userInfo?["message"] as? String ?? "Unknown error"
            launchErrorMessage = "Node \(nodeID) failed: \(msg)"
            showLaunchError = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .mlxStatusUpdate)) { note in
            let nodeID = note.userInfo?["nodeID"] as? String ?? "unknown"
            let status = note.userInfo?["status"] as? String ?? ""
            let msg = note.userInfo?["message"] as? String ?? ""
            lastStatusLine = "\(nodeID): \(status) \(msg)"
        }
        // DELETE IF ERROR LOGGING DOESN'T WORK
    }
}
