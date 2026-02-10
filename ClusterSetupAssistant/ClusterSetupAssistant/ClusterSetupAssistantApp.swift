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
}


@Observable class Devices {
    static let shared = Devices()
    
    var devices: [DeviceInfo] = []
}

@main
struct ClusterSetupAssistantApp: App {
//    var devices = Devices()
    
    let Nodes = 1
    var body: some Scene {
        MenuBarExtra(
            "Menu Bar Example",
            systemImage: "rectangle.3.group"
        ) {
            DashboardView()
//                .environment(devices)
        }
            .menuBarExtraStyle(.window)
        
        Window("Cluster Setup", id: "setup") {
            IntroView()
//                .environment(devices)
                .frame(width: 900, height: 550)
        }
            .windowStyle(.hiddenTitleBar)
    }
}
