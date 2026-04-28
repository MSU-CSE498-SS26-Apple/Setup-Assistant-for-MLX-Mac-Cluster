//
//  Models.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

/// Structs for the data models used in the graph.
struct TBPort: Codable, Equatable {
    let interface: String /// Interface name, like "en0" or "bridge0"
    let portUUID: String /// Unique identifier for the port
    let connectedToUUID: String? /// UUID of the port it's connected to (if any)
}

/// TBHost represents a host in the network graph.
struct TBHost: Codable {
    let hostUUID: String /// This is the unique identifier for the host
    let ports: [TBPort] /// This is the list of ports on the host
}

/// Info for each node/vertice in the graph.
struct HostInfo: Codable {
    let hostUUID: String
    let name: String /// Hostname.
    var ip: String /// IP address.
    let wifiConnected: Bool? /// Is host connected to wifi
    let wifiSSID: String? /// SSID if connected
    let wifiMAC: String? /// MAC address wifi
    let modelName: String
    let deviceName: String
}

/// Info for each edge in the graph
struct GraphEdge: Codable {
    let from: Int /// Node idx
    let to: Int
    let weight: Int /// Num of connections
    let type: String /// Type of connection like thunderbolt
}

/// Interface
struct InterfaceIP: Codable {
    let interface: String /// Interface name
    let ip: String /// IP address
}

/// This is for the overall graph model
struct GraphModel: Codable {
    var nodes: [HostInfo]
    let matrix: [[Int]]
    let edges: [GraphEdge]
    
    let ipAssignments: [String: [String: InterfaceIP]]? /// hostUUID -> [edgeIndex (as String) -> InterfaceIP]
}

/// For reverse indexing ports to their host and port indices :P
typealias ReverseIndex = [String: (Int, Int)] /// portUUID -> (hostIdx, portIdx)
