//
//  MLXMsgDecoder.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/12/26.
//

import Foundation

/// Logging/error msg for debug
enum MLXDecodeError: Error, CustomStringConvertible {
    case missingType // field missing from JSON
    case unknownType(String)
    case invalidJSONObject
    case unsupportedProtocolVersion(Int)
    
    /// Easier to understand msgs
    var description: String {
        switch self {
        case .missingType: return "Missing 'type' field"
        case .unknownType(let t): return "Unknown message type: \(t)"
        case .invalidJSONObject: return "Invalid JSON object"
        case .unsupportedProtocolVersion(let v): return "Unsupported protocol version: \(v)"
        }
    }
}

/// Wrapper around MLX msgs
/// Avoids returning Any type
enum MLXDecodedMessage {
    case launch(MLXLaunchMessage)
    case stop(MLXStopMessage)
    case status(MLXStatusMessage)
}

/// Decodes MLX protocol messages from the leader
/// Supports the TCP we have
final class MLXMsgDecoder {
    private let decoder = JSONDecoder()

    /// Decode raw JSON dict -> MLXDecodedMessage
    func decode(from json: [String: Any]) throws -> MLXDecodedMessage {
        /// Get msg type early so we can send to correct Codable struct
        guard let typeString = json["type"] as? String else {
            throw MLXDecodeError.missingType
        }
        
        /// Should always pass bc TCP layers works but just in case
        /// Check dict can be serialized for JSON decoder
        guard JSONSerialization.isValidJSONObject(json) else {
            throw MLXDecodeError.invalidJSONObject
        }

        /// dict -> Data
        let data = try JSONSerialization.data(withJSONObject: json, options: [])

        /// Route based on type + decode
        switch typeString {
        case MLXMessageType.launch.rawValue:
            let msg = try decoder.decode(MLXLaunchMessage.self, from: data) // decode full launch msg
            
            /// Enforce protocol compatibility
            if msg.protocolVersion != 1 {
                throw MLXDecodeError.unsupportedProtocolVersion(msg.protocolVersion)
            }
            return .launch(msg)

        case MLXMessageType.stop.rawValue:
            let msg = try decoder.decode(MLXStopMessage.self, from: data)
            return .stop(msg)

        case MLXMessageType.status.rawValue,
             MLXMessageType.started.rawValue,
             MLXMessageType.completed.rawValue,
             MLXMessageType.error.rawValue:
            let msg = try decoder.decode(MLXStatusMessage.self, from: data)
            return .status(msg)

        default:
            throw MLXDecodeError.unknownType(typeString) /// Don't decode if msg type unknown
        }
    }
}
