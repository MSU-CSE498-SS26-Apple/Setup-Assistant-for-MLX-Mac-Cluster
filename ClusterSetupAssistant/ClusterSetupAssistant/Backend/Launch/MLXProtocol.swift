//
//  MLXProtocol.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/12/26.
//


import Foundation

/// Message Type Info
enum MLXMessageType: String, Codable {
    case launch = "mlx_launch"
    case stop = "mlx_stop"
    case status = "mlx_status"
    case started = "mlx_started"
    case completed = "mlx_completed"
    case error = "mlx_error"
}

/// Launch Message Info
struct MLXLaunchMessage: Codable {
    let type: MLXMessageType
    let protocolVersion: Int
    let job: JobConfig
    let cluster: ClusterConfig
    let node: NodeConfig
    let peers: [PeerInfo]
}

struct PeerInfo: Codable {
    let nodeID: String
    let hostname: String
    let ipAddresses: [String]
    let rank: Int

}


struct AssetFile: Codable {
    let relativePath: String
    let base64Data: String
}


/// Job Info
struct JobConfig: Codable {
    let jobID: String
    let scriptBase64: String
    let scriptRelativePath: String
    let arguments: [String]
    let environment: [String: String]
    let assets: [AssetFile]
    let performanceProfile: String
}



/// Cluster Configuration
struct ClusterConfig: Codable {
    let worldSize: Int
    let masterAddr: String
    let masterPort: Int
}

/// Node Configuration
struct NodeConfig: Codable {
    let rank: Int
    let nodeID: String
    let hostname: String
}

/// Stop Message
struct MLXStopMessage: Codable {
    let type: MLXMessageType
    let jobID: String
}

/// Status Message (Peer to Leader)
struct MLXStatusMessage: Codable {
    let type: MLXMessageType
    let jobID: String
    let nodeID: String
    let status: MLXJobStatus
    
    /// Error string, human readable
    let message: String?
}

/// Job Status Enum
enum MLXJobStatus: String, Codable {
    case starting
    case running
    case completed
    case failed
}

/// UI notifs
extension Notification.Name {
    static let mlxStatusUpdate = Notification.Name("mlxStatusUpdate")
    static let mlxLaunchError = Notification.Name("mlxLaunchError")
    static let requestContinue = Notification.Name("requestContinue")
    static let requestLaunch = Notification.Name("requestLaunch")
    static let requestLaunchScreen = Notification.Name("requestLaunchScreen")
    static let requestGraphScreen = Notification.Name("requestGraphScreen")
}
