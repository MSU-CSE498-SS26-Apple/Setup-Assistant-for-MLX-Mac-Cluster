//
//  ClusterSetupAssistantApp.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import SwiftUI

struct DeviceInfo : Identifiable {
    let id = UUID()
    let name: String
    let image: String
    let tbConnections: String
    let ifaceMap: String
}


@Observable class Devices {
    var devices: [DeviceInfo] = [
    ]

}

@Observable class AreNodesFound {
    var b: Bool = false
}

@main
struct ClusterSetupAssistantApp: App {
    var devices = Devices()
    var areNodesFound = AreNodesFound()
    var leaderHolder = LeaderHolder()


    var body: some Scene {
        MenuBarExtra(
            "Menu Bar Example",
            systemImage: "rectangle.3.group"
        ) {
            DashboardView()
                .environment(devices)
                .environment(areNodesFound)
                .environment(leaderHolder)
        }
            .menuBarExtraStyle(.window)
        
        Window("Cluster Setup", id: "setup") {
            DiscoveryView()
                .environment(devices)
                .environment(areNodesFound)
                .environment(leaderHolder)
                .frame(width: 900, height: 550)
        }
            .windowStyle(.hiddenTitleBar)
    }
}
