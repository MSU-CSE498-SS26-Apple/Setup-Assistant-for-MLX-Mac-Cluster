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
    
    @State private var showLaunchError = false
    @State private var launchErrorMessage = ""
    @State private var lastStatusLine: String = ""
    
    @State private var pythonFilesInFolder: [URL] = []
    @State private var selectedEntryPoint: URL?
    @State private var showPythonFileImporter = false

    
    private func handleFolderImport(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if let url = urls.first {
                if url.startAccessingSecurityScopedResource() {
                    guard let pythonFiles = try? scanForPythonFiles(in: url) else {
                        launchErrorMessage = "The selected folder does not contain any Python files."
                        showLaunchError = true
                        return
                    }
                    pythonFilesInFolder = pythonFiles
                    selectedFolderURL = url
                    print("Selected folder:", url.lastPathComponent)
                } else {
                    launchErrorMessage = "Failed to access the selected folder. Try copying it somewhere like Desktop and selecting again."
                    showLaunchError = true
                    print("Failed to access security scoped resource")
                }
            }
        case .failure(let error):
            launchErrorMessage = "File selection failed: \(error.localizedDescription)"
            showLaunchError = true
            print("File selection failed:", error)
        }
    }

    private func handleEntryPointImport(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if let url = urls.first, let base = selectedFolderURL {
                if url.absoluteString.hasPrefix(base.absoluteString) {
                    selectedEntryPoint = url
                    print("Selected entry point:", url.lastPathComponent)
                } else {
                    launchErrorMessage = "Entry file must be in the selected folder"
                    showLaunchError = true
                }
            }
        case .failure(let error):
            launchErrorMessage = "File selection failed: \(error.localizedDescription)"
            showLaunchError = true
            print("File selection failed:", error)
        }
    }
    
    private func scanForPythonFiles(in directory: URL) throws -> [URL] {
        let fm = FileManager()
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        
        return urls.filter{$0.pathExtension == "py"}
    }

    @ViewBuilder
    private func entryPointPicker() -> some View {
        VStack {
            Text("Entry Point: ")
            Menu(selectedEntryPoint?.lastPathComponent ?? "Select an entry point") {
                ForEach(pythonFilesInFolder, id: \.self) { file in
                    Button(action: { selectedEntryPoint = file }, label: {
                        Text(file.lastPathComponent)
                    })
                }
                Button {
                    showPythonFileImporter = true
                } label: {
                    Text("Other...")
                }
            }
            .fileImporter(
                isPresented: $showPythonFileImporter,
                allowedContentTypes: [.pythonScript],
                allowsMultipleSelection: false,
                onCompletion: handleEntryPointImport
            )
        }
    }

    @ViewBuilder
    private func selectedFolderBadge(_ url: URL) -> some View {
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

    var body: some View {
        VStack(spacing: 30) {

            Text("Ready to Launch MLX Job")
                .font(.largeTitle)
                .bold()

            Text("Select a folder containing your script")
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
                allowsMultipleSelection: false,
                onCompletion: handleFolderImport
            )
            
            if let url = selectedFolderURL {
                selectedFolderBadge(url)
                entryPointPicker()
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
                
                guard let entryPointURL = selectedEntryPoint else {
                    // DELETE IF NO WORK
                    launchErrorMessage = "No entry point selected."
                    showLaunchError = true
                    // DELETE IF NO WORK

                    print("No entry point selected")
                    return
                }

                Task {
                      await leader.launchCluster(folderURL: folderURL, entryPointURL: entryPointURL)
                  }

            } label: {
                Text("Launch Job")
                    .frame(width: 200, height: 35)
            }
            .buttonStyle(.borderedProminent)
            
            NavigationLink(destination: ClusterMonitorView()) {
                Label("View Cluster Status", systemImage: "server.rack")
            }

            // Picker for performance profiles
            VStack(alignment: .leading, spacing: 10) {
                Text("Performance Profile")
                    .font(.headline)
                
                Picker("Select Profile", selection: $selectedProfile) {
                    ForEach(MemoryProfile.allCases) { profile in
                        Text(profile.rawValue).tag(profile)
                    }
                }
                .pickerStyle(.segmented)
                
                Text(descriptionFor(selectedProfile))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

