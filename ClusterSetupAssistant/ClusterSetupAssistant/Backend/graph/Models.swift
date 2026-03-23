//
//  Models.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// structs for the data models used in the graph
struct TBPort: Codable, Equatable {
    let interface: String // this is interface name, like "en0" or "bridge0"
    let portUUID: String // this is the unique identifier for the port
    let connectedToUUID: String? // this is the UUID of the port it's connected to (if any)
}

// TBHost represents a host in the network graph
struct TBHost: Codable {
    let hostUUID: String // this is the unique identifier for the host
    let ports: [TBPort] // this is the list of ports on the host
}

// info for each node/vertice in the graph
struct HostInfo: Codable {
    let hostUUID: String
    let name: String // hostname
    var ip: String // IP address
    let wifiConnected: Bool? // is host connected to wifi
    let wifiSSID: String? // SSID if connected
    let wifiMAC: String? // MAC address wifi
    let modelName: String
    let deviceName: String
}

// info for each edge in the graph
struct GraphEdge: Codable {
    let from: Int // node idx
    let to: Int
    let weight: Int // num of connections
    let type: String // type of connection like thunderbolt
}

// interface
struct InterfaceIP: Codable {
    let interface: String // interface name
    let ip: String // IP address
}

// this is for the overall graph model
struct GraphModel: Codable {
    var nodes: [HostInfo]
    let matrix: [[Int]]
    let edges: [GraphEdge]
    
    let ipAssignments: [String: [String: InterfaceIP]]? // hostUUID -> [edgeIndex (as String) -> InterfaceIP]
}

// for reverse indexing ports to their host and port indices :P
typealias ReverseIndex = [String: (Int, Int)] // portUUID -> (hostIdx, portIdx)
