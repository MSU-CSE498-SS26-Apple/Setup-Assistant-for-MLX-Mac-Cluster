//
//  DashboardView.swift
//  Dashboard
//
//  Created by Paul Lin on 2/4/26.
//

import SwiftUI
import Network
import Foundation
import AppKit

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


enum PanelMode {
    case main
    case warnings
}

struct WarningTip: Identifiable {
    let id: String
    let type: TipType
    let message: String

    enum TipType {
        case warning, tip, info

        var iconName: String {
            switch self {
            case .warning: return "exclamationmark.triangle.fill"
            case .tip: return "lightbulb.fill"
            case .info: return "info.circle.fill"
            }
        }

        var color: Color {
            switch self {
            case .warning: return .orange
            case .tip: return .blue
            case .info: return .gray
            }
        }
    }
}

extension WarningTip.TipType {
    var backgroundColor: Color {
        switch self {
        case .warning: return Color.orange.opacity(0.15)
        case .tip: return Color.blue.opacity(0.15)
        case .info: return Color.gray.opacity(0.15)
        }
    }
}

// reusable ignore button
struct IgnoreButton: View {
    let tipID: String
    let onIgnore: (String) -> Void
    
    @State private var ignoreIsHovering = false
    
    var body: some View {
        Button {
            withAnimation {
                onIgnore(tipID)
            }
        } label: {
            Image(systemName: "xmark")
                .font(.caption)
                .foregroundColor(ignoreIsHovering ? .red : .secondary)
                .padding(4)
                .background(ignoreIsHovering ? Color.red.opacity(0.2) : Color.clear)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            ignoreIsHovering = hovering
        }
    }
}

struct DashboardView: View {
    @Environment(Devices.self) private var devices: Devices
    @Environment(DiscoveryService.self) private var discoveryService: DiscoveryService
    @Environment(PythonEnvironment.self) private var pythonEnvironment: PythonEnvironment
    @Environment(NavigationManager.self) private var navigationManager: NavigationManager
    
    @State private var hasStartedDiscovery = false
    @State private var showGraph = false
    @State private var localNodeID = UUID().uuidString
    @State private var isSetupWindowOpen = false

    @Environment(AreNodesFound.self) private var areNodesFound
    @Environment(LeaderHolder.self) private var leaderHolder


    @State private var leader: ClusterLeader?
    @State private var peer: ClusterPeer?
    @State private var statusText: String = "Not connected"
    @Environment(\.openWindow) private var openWindow
    
    @State var nodeState: NodeState = .ready
    @State private var panelMode: PanelMode = .main
    @State private var warningsAndTips: [WarningTip] = []
    
    @ObservedObject private var clusterState = ClusterState.shared
    @ObservedObject private var graphState = GraphState.shared

    var isSetup: Bool {
        nodeState != .notSetup && nodeState != .setupInProgress
    }

    @State private var IsSetupHovering = false
    @State private var isWarningsHovering = false
    @State private var isQuitHovering = false
    @State private var mlxBackendInfo: (metalAvailable: Bool, deviceName: String?)?
    @State private var isCheckingBackend = false
    @State private var ignoredWarnings: Set<String> = []
    
    // only check macOS once to reduce lag
    @State private var isLoadingWarnings = true
    
    @State private var hasStartedSetupFlow = false

    private var clusterReadyForLaunch: Bool {
        guard let graph = graphState.graph else { return false }

        let nodeCount = graph.nodes.count
        if nodeCount == 0 { return false }

        if nodeCount == 1 { return true }

        if nodeCount == 2 {
            return graph.edges.count == 1
        }

        guard graph.edges.count == nodeCount else { return false }

        var degree = Array(repeating: 0, count: nodeCount)

        for edge in graph.edges {
            guard edge.from < nodeCount, edge.to < nodeCount else { return false }
            degree[edge.from] += 1
            degree[edge.to] += 1
        }

        return degree.allSatisfy { $0 == 2 }
    }

    private var clusterMenuTitle: String {
        if clusterReadyForLaunch {
            return "Launch Job"
        } else if hasStartedSetupFlow {
            return "Setup Cluster…"
        } else {
            return "Cluster Settings..."
        }
    }
    
    private var refreshWarning: String {
        // another device has joined
        let devicePart = devices.devices
            .map { $0.hostname }
            .sorted()
            .joined(separator: "|")
        
        // another interpreter added
        let interpreterPart = pythonEnvironment.installations
            .map { "\($0.resolvedExecutablePath)-\($0.mlxAvailable)" }
            .sorted()
            .joined(separator: "|")
        
        // different interpreter selected
        let selectedPart = pythonEnvironment.selectedInterpreter?.resolvedExecutablePath ?? "none"
        
        return devicePart + "||" + interpreterPart + "||" + selectedPart
    }
    
    var body: some View {
        ZStack {
            switch panelMode {
            case .main:
                dashboardMain
                    .transition(.move(edge: .leading))
            case .warnings:
                warningsPanel
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.default, value: panelMode)
        .onChange(of: refreshWarning) { _, _ in
            updateWarningsAndTips()
        }
//        .onReceive(clusterState.$peers) { _ in
//            updateWarningsAndTips()
//        }
        
    }


    
    
    var dashboardMain: some View {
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
                
                // Warnings & Tips button
                Button(action: {
                    withAnimation {
                        panelMode = .warnings
                    }
                }) {
                    HStack {
                        if (warningsAndTips.isEmpty) {
                            Text("Warnings & Tips")
                        } else {
                            HStack {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundColor(.orange)
                                Text("Warnings & Tips")
                                    .foregroundColor(.orange)
                            }
                        }
                        Spacer()
                    }
                    .frame(width: 260, height: 15)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)

                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isWarningsHovering ? Color.gray.opacity(0.15) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isWarningsHovering = hovering
                }
                
                .disabled(isSetupWindowOpen)
                .opacity(isSetupWindowOpen ? 0.5 : 1.0)

                // Cluster Settings button
                Button(action: {
                    hasStartedSetupFlow = true

                    if clusterReadyForLaunch {
                        openWindow(id: "setup")
                        navigationManager.navigateToLaunch = true
                    } else {
                        navigationManager.navigateToLaunch = false
                        self.startLeader()
                        nodeState = .setupInProgress
                        openWindow(id: "setup")
                    }
                }) {
                    HStack {
                        Text(clusterMenuTitle)
                        Spacer()
                    }
                        .frame(width: 260, height: 15)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)

                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(IsSetupHovering ? Color.gray.opacity(0.15) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    IsSetupHovering = hovering
                }
//                    HStack {
//                        Text(isSetup ? "Cluster Settings..." : "Setup Cluster…")
//                        Spacer()
//                    }
//                        .frame(width: 260, height: 15)
//                        .padding(.horizontal, 10)
//                        .padding(.vertical, 3)
//
//                        .background(
//                            RoundedRectangle(cornerRadius: 6)
//                                .fill(IsSetupHovering ? Color.gray.opacity(0.15) : Color.clear)
//                        )
//                }
//                .buttonStyle(.plain)
//                .onHover { hovering in
//                    IsSetupHovering = hovering
//                }
                
                // quit button
                Button(action: {
                    NSApp.terminate(nil)
                }) {
                    HStack {
                        Text("Quit")
                        Spacer()
                    }
                    .frame(width: 260, height: 15)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .foregroundColor(isQuitHovering ? .red : .primary)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isQuitHovering ? Color.red.opacity(0.15) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isQuitHovering = hovering
                }
            }
            .frame(width: 260)
            .padding(.bottom, 10)
        }
        .frame(width: 290)
        .onAppear {
            print("[DEBUG] DashboardView onAppear fired")
            startIfNeeded()
            print("[DEBUG] Calling openWindow(id: setup)")
            openWindow(id: "setup")
            print("[DEBUG] openWindow called")
        }
        .onChange(of: discoveryService.devices) { _, newDevices in
            guard peer == nil, leader == nil else { return }
            if let leaderDevice = newDevices.first(where: { $0.isLeader }) {
                startPeer(leaderDevice)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestContinue)) { note in
            guard let nodeID = note.userInfo?["node_id"] as? String else { return }
            peer?.requestContinue()
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestLaunch)) { note in
            guard
                let folderURL = note.userInfo?["folderURL"] as? URL,
                let entryPointURL = note.userInfo?["entryPointURL"] as? URL
            else { return }

            let profile = note.userInfo?["profile"] as? MemoryProfile ?? .balanced
            peer?.requestLaunch(folderURL: folderURL, entryPointURL: entryPointURL, profile: profile)
        }
    }
    
    var warningsPanel: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        withAnimation {
                            panelMode = .main
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                    }

                    Text("Warnings & Tips")
                        .font(.headline)
                    Spacer()
                }

                Divider()

                if warningsAndTips.isEmpty {
                    VStack {
                        Spacer()
                        Text("No Warnings")
                            .font(.title2)
                            .bold()
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(warningsAndTips) { tip in
                            HStack(spacing: 10) {
                                Image(systemName: tip.type.iconName)
                                    .foregroundColor(tip.type.color)
                                
                                Text(tip.message)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                                
                                Spacer()
                                
                                IgnoreButton(tipID: tip.id) { id in
                                    ignoredWarnings.insert(id)
                                    warningsAndTips.removeAll { $0.id == id }
                                }
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(tip.type.backgroundColor)
                            )
                        }
                    }
                }

                Spacer()
                
                if isLoadingWarnings {
                    HStack {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking for warnings...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            .frame(width: 290, height: 300)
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
    }

    func startLeader() {
        // if we're already connected as a peer, don't become a leader
        guard !ClusterState.shared.isConnectedAsPeer else {
            print("[DashboardView] Already a peer — skipping startLeader, just opening window")
            return
        }

        statusText = "No leader found. Becoming leader..."
        guard leader == nil else { return }

        let newLeader = ClusterLeader(nodeID: localNodeID, devices: devices)
        newLeader.setNavigationManager(navigationManager)
        newLeader.setPythonEnvironment(pythonEnvironment)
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
        params.prohibitedInterfaceTypes = [.wiredEthernet]

        let connection = NWConnection(to: leaderDevice.endpoint, using: params)

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                print("Peer TCP ready")

                let newPeer = ClusterPeer(
                    connection: connection,
                    nodeID: localNodeID,
                    onDisconnect: {
                        self.peer = nil
                        guard self.leader == nil else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            if let leaderDevice = self.discoveryService.devices.first(where: { $0.isLeader }) {
                                print("[Peer] Reconnecting to leader after disconnect...")
                                self.startPeer(leaderDevice)
                            } else {
                                print("[Peer] No leader found after disconnect. Will retry via onChange")
                            }
                        }
                    }
                )
                
                newPeer.setNavigationManager(navigationManager)
                newPeer.setPythonEnvironment(pythonEnvironment)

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
    
    private func updateWarningsAndTips() {
        Task {
            isLoadingWarnings = true
            var warningList: [WarningTip] = []
            
            // macOS check
                let outdated = await findOutdatedMacOSDevicesAsync()
                let outdatedDevices = outdated.outdatedDevices
                let latestVer = outdated.latestVer
                
                if !outdatedDevices.isEmpty {
                    if outdatedDevices.count == 1 {
                        let deviceName = outdatedDevices.first?.deviceName ?? "A device"
                        warningList.append(
                            WarningTip(
                                id: "outdated_macOS_\(deviceName)",
                                type: .warning,
                                message: "\(deviceName) needs macOS \(latestVer) update"
                            )
                        )
                    } else {
                        let displayNames = outdatedDevices.prefix(3).map { $0.deviceName }
                        let namesString = displayNames.joined(separator: ", ")
                        
                        if outdatedDevices.count > 3 {
                            let remainingCount = outdatedDevices.count - 3
                            warningList.append(
                                WarningTip(
                                    id: "outdated_macOS_\(namesString)",
                                    type: .warning,
                                    message: "\(namesString) and \(remainingCount) more device\(remainingCount > 1 ? "s" : "") need macOS \(latestVer) update"
                                )
                            )
                            
                        } else {
                            warningList.append(
                                WarningTip(
                                    id: "outdated_macOS_\(namesString)",
                                    type: .warning,
                                    message: "Multiple devices need macOS \(latestVer) update: \(namesString)"
                                )
                            )
                            
                        }
                    }
                }
            
            if MacOSMismatch() {
                warningList.append(
                    WarningTip(
                        id: "mac_OS_mismatch_\(devices.devices)",
                        type: .tip,
                        message: "MacOS version consistency across devices is reccomended for distributed processes"
                    )
                )
            }
            
            // MLX & Python Checks
            
            // Only check selected interpreter
            if let selectedInterpreter = pythonEnvironment.selectedInterpreter {
                
                // Check if MLX is installed
                if !selectedInterpreter.mlxAvailable {
                    warningList.append(
                        WarningTip(
                            id: "no_MLX_\(selectedInterpreter.displayName)",
                            type: .warning,
                            message: "MLX is not installed in the selected Python interpreter. Run: pip install mlx"
                        )
                    )
                } else if let mlxVersion = selectedInterpreter.mlxVersion, mlxVersion != "installed" {
                    
                    // Check if MLX version is latest
                    let latestMLXVersion = await getLatestMLXVersion()
                    
                    if let latest = latestMLXVersion, mlxVersion != latest {
                        warningList.append(
                            WarningTip(
                                id: "outdated_MLX_\(selectedInterpreter.displayName)",
                                type: .tip,
                                message: "MLX \(mlxVersion) is installed. Latest is \(latest). Run: pip install --upgrade mlx"
                            )
                        )
                    }
                    
                    // check mlx and python mismatches
//                    if devices.devices.count > 1 {
//                        let mlxMismatch = MLXMismatch(interpreter: selectedInterpreter)
//                        
//                        if MLXMismatch(interpreter: selectedInterpreter) {
//                            warningList.append(
//                                WarningTip(
//                                    id: "MLX_mimatch_\((selectedInterpreter.displayName))",
//                                    type: .tip,
//                                    message: "Install the same MLX version across nodes to optimize MLX performance."
//                                )
//                            )
//                        }
//                        
//                        if PythonMismatch(interpreter: selectedInterpreter) {
//                            warningList.append(
//                                WarningTip(
//                                    id: "Python_mimatch_\((selectedInterpreter.displayName))",
//                                    type: .tip,
//                                    message: "Install the same Python version across nodes to optimize MLX performance."
//                                )
//                            )
//                        }
//                    }
                    
                    
                    // check mlx backend
                    if mlxBackendInfo == nil || isCheckingBackend == false {
                        isCheckingBackend = true
                        let backendInfo = await checkMLXBackend(for: selectedInterpreter)
                        mlxBackendInfo = backendInfo
                        isCheckingBackend = false
                    }
                    
                    if let backend = mlxBackendInfo {
                        if !backend.metalAvailable {
                            warningList.append(
                                WarningTip(
                                    id: "no_metal_\(selectedInterpreter.displayName)",
                                    type: .info,
                                    message: "Metal backend is not available, MLX is running on CPU. For better performance, use an Apple Silicon Mac with Metal GPU support."
                                )
                            )
                        }
                    }
                    
                    
                    
                    let compatibility = isPythonCompatibleWithMLX(interpreter: selectedInterpreter, mlxVersion: mlxVersion)

                    if !compatibility.compatible {
                        warningList.append(
                            WarningTip(
                                id: "mlx_python_mismatch_\(selectedInterpreter.displayName)",
                                type: .warning,
                                message: compatibility.reason
                            )
                        )
                    }
                }
            }
            
            // Storage check
            let total_memory = clusterState.totalMemory
            if total_memory < 16 {
                // Add storage related warnings here if needed
                warningList.append(
                    WarningTip(
                        id: "small_RAM_\(clusterState.totalMemory)",
                        type: .info,
                        message: "Your current cluster's combined RAM is \(clusterState.totalMemory) GB. Consider upgrading to a cluster with a larger unified RAM if you wish to run larger models."
                    )
                )
            }
            isLoadingWarnings = false
            await MainActor.run {
                warningsAndTips = warningList.filter { !ignoredWarnings.contains($0.id) }
            }
        }
    }

    // MARK: MacOS Tests
    private func findOutdatedMacOSDevicesAsync() async -> (outdatedDevices: [DeviceInfo], latestVer: String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .background).async {
                let result = self.findOutdatedMacOSDevices() // your existing function
                continuation.resume(returning: result)
            }
        }
    }
    
    // compatible but not latest macOS
    private func findOutdatedMacOSDevices() -> (outdatedDevices: [DeviceInfo], latestVer: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/softwareupdate")
        process.arguments = ["-l"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        var latestVersionString: String?
        var latestVersionTuple: (major: Int, minor: Int, patch: Int)?
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            
            let lines = output.components(separatedBy: .newlines)
            
            for line in lines {
                if line.contains("Label:") && line.contains("macOS") {
                    if let versionRange = line.range(of: "\\d+\\.\\d+\\.?\\d*", options: .regularExpression) {
                        let version = String(line[versionRange])
                        
                        let components = version.split(separator: ".").map(String.init)
                        guard components.count >= 2,
                              let major = Int(components[0]),
                              let minor = Int(components[1]) else {
                            continue
                        }
                        
                        let patch = components.count > 2 ? Int(components[2]) ?? 0 : 0
                        
                        if let currentHighest = latestVersionTuple {
                            if major > currentHighest.major ||
                               (major == currentHighest.major && minor > currentHighest.minor) ||
                               (major == currentHighest.major && minor == currentHighest.minor && patch > currentHighest.patch) {
                                latestVersionTuple = (major, minor, patch)
                                latestVersionString = version
                            }
                        } else {
                            latestVersionTuple = (major, minor, patch)
                            latestVersionString = version
                        }
                    }
                }
            }
            
            if let version = latestVersionString {
                print("Latest macOS update available: \(version)")
            }
            
        } catch {
            print("Failed to check for updates: \(error)")
        }
        
        // use latest version or fall back
        let latestVersion = latestVersionTuple ?? (major: 26, minor: 4, patch: 0)
        
        if latestVersionTuple == nil {
            print("Could not determine latest macOS version from softwareupdate, falling back to 26.4.0")
        }
        
        // latest verion to print in warnings sections
        let latestVerStr = latestVersionString ?? "26.4"
        
        
        let minimumVersion = (major: 26, minor: 2, patch: 0)
        
        let outdated = devices.devices.filter { device in
            let versionString = device.macOSVersion
            
            var cleanVersion = versionString
            if cleanVersion.hasPrefix("Version ") {
                cleanVersion = String(cleanVersion.dropFirst("Version ".count))
            }
            cleanVersion = cleanVersion.components(separatedBy: " (").first ?? cleanVersion
            
            let components = cleanVersion.split(separator: ".").map(String.init)
            
            guard components.count >= 2,
                  let major = Int(components[0]),
                  let minor = Int(components[1]) else {
                return false
            }
            
            let patch = components.count > 2 ? Int(components[2]) ?? 0 : 0
            
            let meetsMinimum = (major > minimumVersion.major) ||
                              (major == minimumVersion.major && minor > minimumVersion.minor) ||
                              (major == minimumVersion.major && minor == minimumVersion.minor && patch >= minimumVersion.patch)
            
            let belowLatest = (major < latestVersion.major) ||
                             (major == latestVersion.major && minor < latestVersion.minor) ||
                             (major == latestVersion.major && minor == latestVersion.minor && patch < latestVersion.patch)
            
            return meetsMinimum && belowLatest
        }
        
        return (outdated, latestVerStr)
    }
    
    private func MacOSMismatch() -> Bool{
        if devices.devices.isEmpty {
            return false
        }
        
        let baseMacOS = devices.devices.first?.macOSVersion
        for device in devices.devices {
            if device.macOSVersion != baseMacOS {
                return true
            }
        }
        
        return false
    }
    
    // MARK: MLX Tests
    
    private func getLatestMLXVersion() async -> String? {
        let urlString = "https://pypi.org/pypi/mlx/json"
        guard let url = URL(string: urlString) else {
            print("Invalid URL")
            return nil
        }
        
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let info = json["info"] as? [String: Any],
               let version = info["version"] as? String {
                print("Latest MLX version: \(version)")
                return version
            }
        } catch {
            print("Failed to fetch latest MLX version: \(error)")
        }
        
        return nil
    }
    
    private func findHighestInstalledMLXVersion() -> (version: String?, interpreters: [PythonInterpreter]) {
        
        // testing
        // return ("0.30.0",[])
        
        var highestVersion: (major: Int, minor: Int, patch: Int)?
        var interpretersWithHighest: [PythonInterpreter] = []
        
        for interpreter in pythonEnvironment.installations {
            guard interpreter.mlxAvailable,
                  let versionString = interpreter.mlxVersion,
                  versionString != "installed" else {
                continue
            }
            
            let components = versionString.split(separator: ".").map(String.init)
            
            guard components.count >= 2,
                  let major = Int(components[0]),
                  let minor = Int(components[1]) else {
                continue
            }
            
            let patch = components.count > 2 ? Int(components[2]) ?? 0 : 0
            
            // get highest
            if let currentHighest = highestVersion {
                if major > currentHighest.major {
                    highestVersion = (major, minor, patch)
                    interpretersWithHighest = [interpreter]
                } else if major == currentHighest.major && minor > currentHighest.minor {
                    highestVersion = (major, minor, patch)
                    interpretersWithHighest = [interpreter]
                } else if major == currentHighest.major && minor == currentHighest.minor && patch > currentHighest.patch {
                    highestVersion = (major, minor, patch)
                    interpretersWithHighest = [interpreter]
                } else if major == currentHighest.major && minor == currentHighest.minor && patch == currentHighest.patch {
                    interpretersWithHighest.append(interpreter)
                }
            } else {
                highestVersion = (major, minor, patch)
                interpretersWithHighest = [interpreter]
            }
        }
        
        let versionString = highestVersion.map { "\($0.major).\($0.minor).\($0.patch)" }
        return (versionString, interpretersWithHighest)
        
        
    }
    
    private func checkMLXBackend(for interpreter: PythonInterpreter) async -> (metalAvailable: Bool, deviceName: String?) {
        print("[MLX Backend] Checking backend for: \(interpreter.displayName)")
        
        let script = """
        import mlx.core as mx
        try:
            metal_available = mx.metal.is_available()
            device_info = mx.device_info()
            device_name = device_info.get('device_name', 'unknown')
            print(f"METAL_AVAILABLE:{metal_available}")
            print(f"DEVICE_NAME:{device_name}")
        except Exception as e:
            print(f"ERROR:{e}")
        """
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: interpreter.resolvedExecutablePath)
        process.arguments = ["-c", script]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        var metalAvailable = false
        var deviceName: String? = nil
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            
            let lines = output.components(separatedBy: .newlines)
            for line in lines {
                if line.hasPrefix("METAL_AVAILABLE:") {
                    let value = line.replacingOccurrences(of: "METAL_AVAILABLE:", with: "")
                    metalAvailable = value.lowercased() == "true"
                } else if line.hasPrefix("DEVICE_NAME:") {
                    deviceName = line.replacingOccurrences(of: "DEVICE_NAME:", with: "")
                }
            }
        } catch {
            print("[MLX Backend] Failed: \(error)")
        }
        
        return (metalAvailable, deviceName)
    }
    
    func MLXMismatch(interpreter: PythonInterpreter)-> Bool {
        let currMLX = interpreter.mlxVersion
        
        for peer in clusterState.peers {
            
            if let isSelf = peer["is_self"] as? Bool, isSelf {
                continue
            }
            
            // peer doesn't have MLX
            guard let peerMLX = peer["mlx_version"] as? String else {
                return true
            }
            
            if peerMLX.isEmpty || peerMLX == "Not installed" {
                return true
            }
            
            // peer has MLX
            if peerMLX != currMLX {
                return true
            }
        }
        return false
    }
    
    
    // MARK: Python Tests
    
    func getBestPythonVersion(for mlxVersion: String) -> (min: String, recommended: String, max: String)? {
        let components = mlxVersion.split(separator: ".").map(String.init)
        guard components.count >= 2,
              let major = Int(components[0]),
              let minor = Int(components[1]) else {
            return nil
        }

        // MLX 0.31.x and 0.30.x
        if major == 0 && minor >= 30 {
            return (min: "3.10", recommended: "3.11 or 3.12", max: "3.12")
        }
        // MLX 0.20.x - 0.29.x
        else if major == 0 && minor >= 20 {
            return (min: "3.10", recommended: "3.10 or 3.11", max: "3.11")
        }

        // Default fallback based on official docs
        return (min: "3.10", recommended: "3.11", max: "3.12")
    }

    func isPythonCompatibleWithMLX(interpreter: PythonInterpreter, mlxVersion: String) -> (compatible: Bool, reason: String) {
        guard let bestVersion = getBestPythonVersion(for: mlxVersion) else {
            return (false, "Could not determine compatibility")
        }

        let minComponents = bestVersion.min.split(separator: ".").map(String.init)
        let maxComponents = bestVersion.max.split(separator: ".").map(String.init)

        guard minComponents.count >= 2,
              maxComponents.count >= 2,
              let minMajor = Int(minComponents[0]),
              let minMinor = Int(minComponents[1]),
              let maxMajor = Int(maxComponents[0]),
              let maxMinor = Int(maxComponents[1]) else {
            return (false, "Could not parse version requirements")
        }

        let pythonMajor = interpreter.major
        let pythonMinor = interpreter.minor

        let isMinCompatible = (pythonMajor > minMajor) || (pythonMajor == minMajor && pythonMinor >= minMinor)
        let isMaxCompatible = (pythonMajor < maxMajor) || (pythonMajor == maxMajor && pythonMinor <= maxMinor)

        if isMinCompatible && isMaxCompatible {
            return (true, "Compatible - Python \(interpreter.version) works with MLX \(mlxVersion)")
        } else if pythonMajor < minMajor || (pythonMajor == minMajor && pythonMinor < minMinor) {
            return (false, "Python \(interpreter.version) is too old. MLX \(mlxVersion) requires Python \(bestVersion.min)+")
        } else {
            return (false, "Python \(interpreter.version) may not be compatible. MLX \(mlxVersion) works best with Python \(bestVersion.recommended)")
        }
    }
    
    func PythonMismatch(interpreter: PythonInterpreter)-> Bool {
        let currPython = interpreter.version
        
        for peer in clusterState.peers {
            if let isSelf = peer["is_self"] as? Bool, isSelf {
                continue
            }
            
            // peer doesn't have interpreter selected
            guard let peerPython = peer["python_version"] as? String else {
                return true
            }
            
            if peerPython.isEmpty {
                return true
            }
            
            // peer has Python
            if peerPython != currPython {
                return true
            }
        }
        return false
    }

}
