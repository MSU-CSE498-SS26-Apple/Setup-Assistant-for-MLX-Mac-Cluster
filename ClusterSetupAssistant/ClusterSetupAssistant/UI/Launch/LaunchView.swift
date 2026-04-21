//
//  LaunchView.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/12/26.
//

import SwiftUI
import UniformTypeIdentifiers

struct LaunchView: View {
    @Environment(\.dismiss) private var dismiss

    @Environment(AreNodesFound.self) private var areNodesFound
    @Environment(LeaderHolder.self) private var leaderHolder
    @Environment(NavigationManager.self) private var navigationManager
    @Environment(LeaderHolder.self) private var leaderholder
    
    @ObservedObject private var clusterState = ClusterState.shared

    @State private var selectedFolderURL: URL?
    @State private var showFileImporter = false
    
    @State private var showLaunchError = false
    @State private var launchErrorMessage = ""
    @State private var lastStatusLine: String = ""
    
    @State private var pythonFilesInFolder: [URL] = []
    @State private var selectedEntryPoint: URL?
    @State private var showPythonFileImporter = false

    @State private var selectedProfile: MemoryProfile = .balanced

    private func descriptionFor(_ profile: MemoryProfile) -> String {
        switch profile {
        case .highPerformance: return "Uses up to 90% of total memory."
        case .balanced: return "Uses up to 70% of total memory."
        case .conserve: return "Uses up to 40% of total memory."
        }
    }

    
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
                    
                    if let mainFile = pythonFilesInFolder.first(where: {$0.lastPathComponent == "main.py"}) {
                        selectedEntryPoint = mainFile
                    }
                    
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

    @State private var hasLaunched: Bool = false
    @State private var isChangingScript: Bool = false
    @State private var isFolderHovered: Bool = false
    @State private var isLaunching: Bool = false

    private var showFolderPicker: Bool {
        !hasLaunched || isChangingScript
    }

    private var canLaunch: Bool {
        if showFolderPicker {
            return selectedFolderURL != nil && selectedEntryPoint != nil
        }
        return true
    }

    @ViewBuilder
    private func folderDropZone() -> some View {
        Button {
            showFileImporter = true
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        isFolderHovered ? Color.accentColor : Color.secondary.opacity(0.3),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(isFolderHovered
                                  ? Color.accentColor.opacity(0.06)
                                  : Color.primary.opacity(0.02))
                    )
                    .animation(.easeOut(duration: 0.15), value: isFolderHovered)

                if let url = selectedFolderURL {
                    // Folder chosen — show confirmation state
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.green.opacity(0.15))
                                .frame(width: 44, height: 44)
                            Image(systemName: "checkmark")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.green)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.primary)
                            Text("Tap to choose a different folder")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                } else {
                    // Empty state
                    VStack(spacing: 10) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 32, weight: .light))
                            .foregroundColor(isFolderHovered ? .accentColor : .secondary)
                            .animation(.easeOut(duration: 0.15), value: isFolderHovered)
                        Text("Select Job Folder")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                        Text("Choose a folder containing your Python script")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in isFolderHovered = hovering }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false,
            onCompletion: handleFolderImport
        )
    }

    @ViewBuilder
    private func entryPointRow() -> some View {
        HStack(spacing: 0) {
            // Label section
            HStack(spacing: 8) {
                Image(systemName: "doc.text")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Text("Entry Point")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }
//            .frame(width: 110, alignment: .leading)

            Divider()
                .frame(height: 20)
                .padding(.horizontal, 12)

            // Menu
            Menu {
                ForEach(pythonFilesInFolder, id: \.self) { file in
                    Button(action: { selectedEntryPoint = file }) {
                        Label(file.lastPathComponent, systemImage: "doc.text")
                    }
                }
                Divider()
                Button {
                    showPythonFileImporter = true
                } label: {
                    Label("Browse…", systemImage: "folder")
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedEntryPoint?.lastPathComponent ?? "Choose a .py file")
                        .font(.system(size: 13, weight: selectedEntryPoint == nil ? .regular : .medium))
                        .foregroundColor(selectedEntryPoint == nil ? .secondary : .primary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .fileImporter(
                isPresented: $showPythonFileImporter,
                allowedContentTypes: [.pythonScript],
                allowsMultipleSelection: false,
                onCompletion: handleEntryPointImport
            )

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    /// Compact summary card shown after a successful launch (re-launch mode).
    @ViewBuilder
    private func relaunchSummaryCard() -> some View {
        if let folderURL = selectedFolderURL, let entryURL = selectedEntryPoint {
            VStack(spacing: 0) {
                // Folder row
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Text(folderURL.lastPathComponent)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)

                Divider().padding(.horizontal, 16)

                // Script row
                HStack(spacing: 12) {
                    Image(systemName: "doc.text.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Text(entryURL.lastPathComponent)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()

                    // Change script button inline
                    Button {
                        isChangingScript = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                                .font(.system(size: 11, weight: .medium))
                            Text("Change")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(0.1))
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }
    
    // peer screen mirroring
    private func handleBackToGraph() {
        let myID = clusterState.localNodeID
        if clusterState.isLeader || leaderholder.leader != nil {
            leaderholder.leader?.leaderViewChanged(to: .graph)
        } else {
            NotificationCenter.default.post(
                name: .requestGraphScreen,
                object: nil,
                userInfo: ["node_id": myID]
            )
            
        }
    }
    

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            
            VStack(spacing: 6) {
                Text(hasLaunched && !isChangingScript ? "Launch Another Job" : "Launch MLX Job")
                    .font(.system(size: 22, weight: .semibold))
                    .animation(.easeInOut, value: hasLaunched && !isChangingScript)
                
                Text(hasLaunched && !isChangingScript
                     ? "Re-run the same script on the same cluster, or change the script below."
                     : "Select a folder and entry point to distribute across your cluster.")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .animation(.easeInOut, value: hasLaunched && !isChangingScript)
            }
            
            Spacer()
            
            VStack(spacing: 10){
                VStack(spacing: 10) {
                    if showFolderPicker {
                        folderDropZone()
                        if selectedFolderURL != nil {
                            entryPointRow()
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    } else {
                        relaunchSummaryCard()
                    }
                }
                .animation(.easeOut(duration: 0.2), value: selectedFolderURL != nil)
                .padding(.horizontal, 32)
                //            .frame(maxWidth: 560)
                
                
                // MARK: - Performance Profile
                
                VStack(alignment: .leading, spacing: 12) {
                    
                    // Header
                    HStack(spacing: 8) {
                        Image(systemName: "speedometer")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                        
                        Text("Performance Profile")
                            .font(.system(size: 15, weight: .semibold))
                        
                        Spacer()
                        // Description
                        Text(descriptionFor(selectedProfile))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .animation(.easeInOut(duration: 0.2), value: selectedProfile)
                    }
                    
                    HStack(spacing: 8) {
                        ForEach(MemoryProfile.allCases) { profile in
                            ProfileButton(profile: profile, selectedProfile: $selectedProfile)
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .padding(.horizontal, 32)
            }
            .padding(.vertical, 24)
            
            
            Spacer()

            VStack(spacing: 12) {
                Divider()

                HStack(spacing: 12) {
                    Button(action: {
                        navigationManager.navigateToLaunch = false
                        dismiss()
                        handleBackToGraph()
                    }) {
                        HStack {
                            Image(systemName: "chevron.left")
                            Text("Back")
                        }
                        .frame(height: 25)
                    }
                    .controlSize(.large)
                    .foregroundColor(.blue)
                    
                    NavigationLink(destination: ClusterMonitorView()) {
                        HStack(spacing: 6) {
                            Image(systemName: "chart.xyaxis.line")
                                .font(.system(size: 13))
                            Text("Cluster Health")
                        }
                        .frame(height: 25)
                    }
                    .controlSize(.large)

                    Spacer()

                    // Primary launch button
                    Button {
                        if hasLaunched && !isChangingScript {
                            // Relaunch
                            if let leader = leaderHolder.leader {
                                Task {
                                    isLaunching = true
                                    await leader.relaunchCluster(profile: selectedProfile)
                                    await MainActor.run { isLaunching = false }
                                }
                            } else {
                                // Peer relaunch — notify DashboardView
                                guard let folderURL = selectedFolderURL,
                                      let entryPointURL = selectedEntryPoint else { return }
                                isLaunching = true
                                NotificationCenter.default.post(
                                    name: .requestLaunch,
                                    object: nil,
                                    userInfo: ["folderURL": folderURL, "entryPointURL": entryPointURL, "profile": selectedProfile]
                                )
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                    isLaunching = false
                                }
                            }
                        } else {
                            guard let folderURL = selectedFolderURL else {
                                launchErrorMessage = "No folder selected."
                                showLaunchError = true
                                return
                            }
                            guard let entryPointURL = selectedEntryPoint else {
                                launchErrorMessage = "No entry point selected."
                                showLaunchError = true
                                return
                            }

                            if let leader = leaderHolder.leader {
                                // This device is the TCP leader — launch directly
                                Task {
                                    isLaunching = true
                                    await leader.launchCluster(folderURL: folderURL, entryPointURL: entryPointURL, profile: selectedProfile)
                                    await MainActor.run {
                                        hasLaunched = true
                                        isChangingScript = false
                                        isLaunching = false
                                    }
                                }
                            } else {
                                // This device is a peer — forward to leader
                                isLaunching = true
                                NotificationCenter.default.post(
                                    name: .requestLaunch,
                                    object: nil,
                                    userInfo: ["folderURL": folderURL, "entryPointURL": entryPointURL, "profile": selectedProfile]
                                )
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                    isLaunching = true
                                    hasLaunched = true
                                    isChangingScript = false
                                    isLaunching = false
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isLaunching {
                                ProgressView()
                                    .scaleEffect(0.7)
                                    .tint(.white)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(hasLaunched && !isChangingScript ? "Launch Again" : "Launch Job")
                        }
                        .frame(height: 25)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canLaunch || isLaunching)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 20)
            }
        }
        .navigationBarBackButtonHidden(true)
        //.frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("MLX Launch", isPresented: $showLaunchError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(launchErrorMessage)
        }
        .onReceive(NotificationCenter.default.publisher(for: .mlxLaunchError)) { note in
            let nodeID = note.userInfo?["nodeID"] as? String ?? "unknown"
            let msg    = note.userInfo?["message"] as? String ?? "Unknown error"
            launchErrorMessage = "Node \(nodeID) failed: \(msg)"
            showLaunchError = true
            isLaunching = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .mlxStatusUpdate)) { note in
            let nodeID = note.userInfo?["nodeID"] as? String ?? "unknown"
            let status = note.userInfo?["status"] as? String ?? ""
            let msg    = note.userInfo?["message"] as? String ?? ""
            lastStatusLine = "\(nodeID): \(status) \(msg)"
        }
        .onDisappear {
            navigationManager.navigateToLaunch = false
        }
    }
}

private struct ProfileButton: View {
    let profile: MemoryProfile
    @Binding var selectedProfile: MemoryProfile
    @State private var isHovered = false

    var isSelected: Bool { selectedProfile == profile }

    var body: some View {
        Button {
            selectedProfile = profile
        } label: {
            Text(profile.rawValue)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isSelected ? .accentColor : .secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected
                              ? Color.accentColor.opacity(0.12)
                              : isHovered ? Color.primary.opacity(0.06) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}
