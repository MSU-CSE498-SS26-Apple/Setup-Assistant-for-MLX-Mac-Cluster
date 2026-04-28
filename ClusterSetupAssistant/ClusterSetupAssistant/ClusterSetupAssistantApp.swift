//
//  ClusterSetupAssistantApp.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import SwiftUI
import Network

struct DeviceInfo : Identifiable {
    let id = UUID()
    let tbConnections: String
    let ifaceMap: String
    let deviceName: String
    let modelName: String
    let hostname: String
    let chipName: String
    let unifiedMemory: String
    let macOSVersion: String
}

@Observable class Devices {
    var devices: [DeviceInfo] = []
    
    func addDevice(_ device: DeviceInfo) {
        devices.append(device)
    }
}

@Observable class AreNodesFound {
    var b: Bool = false
}

/// Global reference set in App.init() so AppDelegate can reach dependencies
var gApp: ClusterSetupAssistantApp?

class AppDelegate: NSObject, NSApplicationDelegate {
    var setupWindow: NSWindow?
    var leaderDiscoveryTimer: Timer?

    /// Must be stored so ARC doesn't deallocate them
    var peer: ClusterPeer?
    var leader: ClusterLeader?

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("[DEBUG] applicationDidFinishLaunching fired")
        openSetupWindow()
    }

    func openSetupWindow() {
        if let existing = setupWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard let app = gApp else {
            print("[DEBUG] gApp is nil — cannot open setup window")
            return
        }

        /// Show the window immediately
        let contentView = DiscoveryView()
            .environment(app.devices)
            .environment(app.areNodesFound)
            .environment(app.leaderHolder)
            .environment(app.discoveryService)
            .environment(app.pythonEnvironment)
            .environment(app.navigationManager)
            .frame(width: 900, height: 550)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 550),
            styleMask: [.fullSizeContentView, .titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Cluster Setup"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = NSHostingView(rootView: contentView)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.setupWindow = window
        print("[DEBUG] Setup window created and shown")

        /// After 1.5s decide role based on whether a leader exists on the network
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            if ClusterState.shared.isConnectedAsPeer { return }

            if let leaderDevice = app.discoveryService.devices.first(where: { $0.isLeader }) {
                print("[DEBUG] Found existing leader '\(leaderDevice.name)' — connecting as peer")
                self.startPeer(leaderDevice: leaderDevice, app: app)
            } else {
                print("[DEBUG] No leader found after 1.5s — becoming leader")
                self.startLeader(app: app)
            }
        }

        /// Poll every 0.5s for up to 10s to catch a late-discovered leader
        var pollCount = 0
        leaderDiscoveryTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            pollCount += 1

            if ClusterState.shared.isConnectedAsPeer || self.leader != nil || pollCount > 20 {
                timer.invalidate()
                self.leaderDiscoveryTimer = nil
                return
            }

            if let leaderDevice = app.discoveryService.devices.first(where: { $0.isLeader }) {
                print("[DEBUG] Poll \(pollCount): Found leader '\(leaderDevice.name)' — connecting as peer")
                timer.invalidate()
                self.leaderDiscoveryTimer = nil
                self.startPeer(leaderDevice: leaderDevice, app: app)
            }
        }
    }

    private func startLeader(app: ClusterSetupAssistantApp) {
        guard !ClusterState.shared.isConnectedAsPeer else {
            print("[DEBUG] Already a peer — skipping startLeader")
            return
        }
        guard leader == nil, app.leaderHolder.leader == nil else {
            print("[DEBUG] Leader already exists — skipping startLeader")
            return
        }

        let localNodeID = UUID().uuidString
        let newLeader = ClusterLeader(nodeID: localNodeID, devices: app.devices)
        newLeader.setNavigationManager(app.navigationManager)
        newLeader.setPythonEnvironment(app.pythonEnvironment)

        self.leader = newLeader  /// retain it

        DispatchQueue.main.async {
            app.leaderHolder.leader = newLeader
            app.discoveryService.leader = newLeader
        }

        app.discoveryService.becomeLeader(
            onConnection: { connection in
                newLeader.handleIncomingConnection(connection)
            },
            onReady: {
                newLeader.start()
                newLeader.name = Host.current().localizedName ?? "This Mac"
                print("[DEBUG] Leader started: \(newLeader.name)")
            }
        )
    }

    private func startPeer(leaderDevice: Device, app: ClusterSetupAssistantApp) {
        guard !ClusterState.shared.isConnectedAsPeer else {
            print("[DEBUG] Already connecting as peer — skipping duplicate startPeer")
            return
        }
        if leaderDevice.id == app.discoveryService.leaderID { return }
        if leaderDevice.name == Host.current().localizedName { return }

        DispatchQueue.main.async {
            ClusterState.shared.isConnectedAsPeer = true
        }

        let params = NWParameters.tcp
        params.includePeerToPeer = true
        params.prohibitedInterfaceTypes = [.wiredEthernet]

        let connection = NWConnection(to: leaderDevice.endpoint, using: params)
        let localNodeID = UUID().uuidString

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                print("[DEBUG] Peer TCP ready — joining cluster")
                let newPeer = ClusterPeer(
                    connection: connection,
                    nodeID: localNodeID,
                    onDisconnect: { [weak self] in
                        DispatchQueue.main.async {
                            ClusterState.shared.isConnectedAsPeer = false
                            self?.peer = nil
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            guard let self, self.leader == nil else { return }
                            if let leader = app.discoveryService.devices.first(where: { $0.isLeader }) {
                                self.startPeer(leaderDevice: leader, app: app)
                            }
                        }
                    }
                )
                newPeer.setNavigationManager(app.navigationManager)
                newPeer.setPythonEnvironment(app.pythonEnvironment)
                self.peer = newPeer  // retain so ARC doesn't deallocate

                /// Wire up notification handlers so UI actions on this device
                /// correctly forward to the leader via this peer connection.
                /// DashboardView's own peer property is nil since we manage it here.
                NotificationCenter.default.addObserver(
                    forName: .requestLaunch,
                    object: nil,
                    queue: .main
                ) { [weak self] note in
                    guard
                        let folderURL = note.userInfo?["folderURL"] as? URL,
                        let entryPointURL = note.userInfo?["entryPointURL"] as? URL
                    else { return }
                    let profile = note.userInfo?["profile"] as? MemoryProfile ?? .balanced
                    self?.peer?.requestLaunch(folderURL: folderURL, entryPointURL: entryPointURL, profile: profile)
                }

                NotificationCenter.default.addObserver(
                    forName: .requestContinue,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    self?.peer?.requestContinue()
                }

                newPeer.start()

            case .failed(let error):
                print("[DEBUG] Peer connection failed: \(error)")
                DispatchQueue.main.async {
                    ClusterState.shared.isConnectedAsPeer = false
                }
            default:
                break
            }
        }

        connection.start(queue: .main)
    }
}

@main
struct ClusterSetupAssistantApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var devices = Devices()
    var areNodesFound = AreNodesFound()
    var leaderHolder = LeaderHolder()
    var discoveryService = DiscoveryService()
    var pythonEnvironment = PythonEnvironment()
    var navigationManager = NavigationManager()

    init() {
        RuntimeManager.shared = RuntimeManager(pythonEnvironment: pythonEnvironment)
        gApp = self
        print("[DEBUG] gApp set in App.init()")
    }

    var body: some Scene {
        MenuBarExtra(
            "Cluster Setup Assistant",
            image: .menuIcon
        ) {
            DashboardView()
                .environment(devices)
                .environment(areNodesFound)
                .environment(leaderHolder)
                .environment(discoveryService)
                .environment(pythonEnvironment)
                .environment(navigationManager)
        }
        .menuBarExtraStyle(.window)

        /// Keep this so openWindow(id: "setup") from DashboardView still works
        WindowGroup(id: "setup") {
            DiscoveryView()
                .environment(devices)
                .environment(areNodesFound)
                .environment(leaderHolder)
                .environment(discoveryService)
                .environment(pythonEnvironment)
                .environment(navigationManager)
                .frame(width: 900, height: 550)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
        .commands {
            PythonCommands(pythonEnvironment: pythonEnvironment)
        }
    }
}
