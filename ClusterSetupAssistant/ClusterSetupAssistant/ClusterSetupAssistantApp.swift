//
//  ClusterSetupAssistantApp.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import SwiftUI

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

@main
struct ClusterSetupAssistantApp: App {
    var devices = Devices()
    var areNodesFound = AreNodesFound()
    var leaderHolder = LeaderHolder()
    var discoveryService = DiscoveryService()
    
    var pythonEnvironment = PythonEnvironment()
    var navigationManager = NavigationManager()

    init() {
        
//        // For wiping AppStorage data in dev
//        #if DEBUG
//        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
//        UserDefaults.standard.synchronize()
//        #endif
        
        RuntimeManager.shared = RuntimeManager(pythonEnvironment: pythonEnvironment)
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
        
        Window("Cluster Setup", id: "setup") {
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
