//
//  IntroView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is the main screen for node discovery and where everything dynamic happens.
//  All events and popups are scripted and activated via buttons for now. 
//

import SwiftUI

// Enum for sidebar options
// Note: I learned a lot of the sidebar stuff from this video: https://www.youtube.com/watch?v=8buuKon6ZdQ
enum SidebarItem: String, Identifiable, CaseIterable {
    var id: String { rawValue }

    case overview = "Overview"
}

// This is code from the scripted "Add Node" stuff, gonna need to be modified to work with backend logic
struct NodeItemView: View {
    let index: Int
    var body: some View {
        VStack {
            Image("Mac_Studio_Image")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 80)
                .foregroundColor(.gray)
            Text("Node \(index)")
                .font(.caption)
        }
    }
}

struct MainView: View {
    @State private var selection: SidebarItem? = .overview  // For the sidebar

    @State private var showError = false    // activated by the error button
    @State private var showDeviceDiscovery = false  // This activates the device discovery process/popup

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                NavigationLink(value: item) {
                    Label(item.rawValue, systemImage: "square.grid.2x2")
                }
            }
            .navigationTitle("View Clusters")
        } detail: {
            // This is the actual content area, it's blank for now but this is where the graph stuff would go
            ZStack {
                // Just keeping it blank temporarily
                Color.clear

                // Error popup
                if showError {
                    ErrorPopup(isShown: $showError)
                }

            }
            .toolbar {
                ToolbarItem {
                    Button(action: { showError = true }) {
                        Text("Error")
                            .foregroundColor(.red)
                    }
                }
                ToolbarItem {
                    Button(action: { showDeviceDiscovery = true }) {
                        Image(systemName: "plus")
                    }
                }
            }
        
        }
        // Sheets are basically fancier popups, with more space available
        .sheet(isPresented: $showDeviceDiscovery) {
            DeviceDiscoveryView(isShown: $showDeviceDiscovery)
        }

    }   

}