//
//  ClusterSetupAssistantApp.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import SwiftUI

@main
struct ClusterSetupAssistantApp: App {
    var body: some Scene {
            MenuBarExtra(
                "Menu Bar Example",
                systemImage: "rectangle.3.group"
            ) {
                DashboardView()
            }
            .menuBarExtraStyle(.window)
            
            Window("Cluster Setup", id: "cluster-setup") {
                IntroView()
                    .frame(width: 900, height: 550)
            }
                .windowStyle(.hiddenTitleBar)

//            ContentView()
    }
}
