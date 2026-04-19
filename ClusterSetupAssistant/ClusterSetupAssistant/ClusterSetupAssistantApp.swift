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

// Global reference set in App.init() so AppDelegate can reach it
var gApp: ClusterSetupAssistantApp?

class AppDelegate: NSObject, NSApplicationDelegate {
    var setupWindow: NSWindow?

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

        // Replicate exactly what the dashboard "Setup Cluster" button does
        startLeader(app: app)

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
    }

    private func startLeader(app: ClusterSetupAssistantApp) {
        // Don't become leader if already connected as peer
        guard !ClusterState.shared.isConnectedAsPeer else {
            print("[DEBUG] Already a peer — skipping startLeader")
            return
        }

        guard app.leaderHolder.leader == nil else {
            print("[DEBUG] Leader already exists — skipping startLeader")
            return
        }

        let localNodeID = UUID().uuidString
        let newLeader = ClusterLeader(nodeID: localNodeID, devices: app.devices)
        newLeader.setNavigationManager(app.navigationManager)
        newLeader.setPythonEnvironment(app.pythonEnvironment)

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

        // Keep this so openWindow(id: "setup") from DashboardView still works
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
