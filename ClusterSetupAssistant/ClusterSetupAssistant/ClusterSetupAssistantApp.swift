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
//    var devices: [DeviceInfo] = [
//        DeviceInfo(name: "Jupiter", image: "mac-studio-2025", tbConnections: "", ifaceMap: ""),
//        DeviceInfo(name: "Neptune", image: "mac-studio-2025", tbConnections: "", ifaceMap: ""),
//        DeviceInfo(name: "Saturn", image: "mac-studio-2025", tbConnections: "", ifaceMap: ""),
//        DeviceInfo(name: "Mercury", image: "mac-studio-2025", tbConnections: "", ifaceMap: ""),
//        DeviceInfo(name: "Mars", image: "mac-studio-2025", tbConnections: "", ifaceMap: ""),
//    ]
    static let jupiterUUID = "UUID-JUPITER-1"
    static let neptuneUUID = "UUID-NEPTUNE-1"
    static let saturnUUID = "UUID-SATURN-1"
    static let mercuryUUID = "UUID-MERCURY-1"
    static let marsUUID = "UUID-MARS-1"

    var devices: [DeviceInfo] = [

        DeviceInfo(
            name: "Jupiter",
            image: "mac-studio-2025",
            tbConnections: """
            {
              "SPThunderboltDataType": [
                {
                  "domain_uuid_key": "\(jupiterUUID)",
                  "device_name_key": "Jupiter",
                  "receptacle_1_tag": { "receptacle_id_key": "0" },
                  "_items": [
                    { "domain_uuid_key": "\(neptuneUUID)" }
                  ]
                }
              ]
            }
            """,
            ifaceMap: """
            Thunderbolt 0: en5
            """
        ),

        DeviceInfo(
            name: "Neptune",
            image: "mac-studio-2025",
            tbConnections: """
            {
              "SPThunderboltDataType": [
                {
                  "domain_uuid_key": "\(neptuneUUID)",
                  "device_name_key": "Neptune",
                  "receptacle_1_tag": { "receptacle_id_key": "0" },
                  "_items": [
                    { "domain_uuid_key": "\(jupiterUUID)" }
                  ]
                }
              ]
            }
            """,
            ifaceMap: """
            Thunderbolt 0: en6
            """
        ),

        DeviceInfo(
            name: "Saturn",
            image: "mac-studio-2025",
            tbConnections: """
            {
              "SPThunderboltDataType": [
                {
                  "domain_uuid_key": "\(saturnUUID)",
                  "device_name_key": "Saturn",
                  "receptacle_1_tag": { "receptacle_id_key": "0" },
                  "_items": [
                    { "domain_uuid_key": "\(mercuryUUID)" }
                  ]
                }
              ]
            }
            """,
            ifaceMap: """
            Thunderbolt 0: en7
            """
        ),

        DeviceInfo(
            name: "Mercury",
            image: "mac-studio-2025",
            tbConnections: """
            {
              "SPThunderboltDataType": [
                {
                  "domain_uuid_key": "\(mercuryUUID)",
                  "device_name_key": "Mercury",
                  "receptacle_1_tag": { "receptacle_id_key": "0" },
                  "_items": [
                    { "domain_uuid_key": "\(saturnUUID)" }
                  ]
                }
              ]
            }
            """,
            ifaceMap: """
            Thunderbolt 0: en8
            """
        ),

        DeviceInfo(
            name: "Mars",
            image: "mac-studio-2025",
            tbConnections: """
            {
              "SPThunderboltDataType": [
                {
                  "domain_uuid_key": "\(marsUUID)",
                  "device_name_key": "Mars",
                  "receptacle_1_tag": { "receptacle_id_key": "0" },
                  "_items": []
                }
              ]
            }
            """,
            ifaceMap: """
            Thunderbolt 0: en9
            """
        )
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
