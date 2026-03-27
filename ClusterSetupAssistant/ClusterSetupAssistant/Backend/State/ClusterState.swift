//
//  ClusterState.swift
//
//
//  Created by Amelia Marine on 2/5/26.
//

import Foundation
import Combine

final class ClusterState: ObservableObject {

    static let shared = ClusterState()

    @Published var peers: [[String: Any]] = []
    @Published var totalPeers: Int = 0
    @Published var isLeader: Bool = false
    @Published var localNodeID: String? = nil
    @Published var leaderNodeID: String? = nil
    @Published var isConnectedAsPeer: Bool = false
    @Published var totalMemory: Int = 0
    @Published var thunderboltPorts: [TBPort] = []

    // This keeps track of each node's telemetry data so live charts can be displayed for other nodes
    @Published var telemetryHistory: [String: [String: [TelemetryPoint]]] = [:]

    var hasLeader: Bool { leaderNodeID != nil }

    private init() {}
    
    func setLocalNodeID(_ id: String) {
        DispatchQueue.main.async { self.localNodeID = id }
    }

    func update(from json: [String: Any]) {
        let total = json["total_peers"] as? Int ?? 0
        let newPeers = json["peers"] as? [[String: Any]] ?? []
        let leaderNodeID = json["leader_node_id"] as? String

        let leaderFlag: Bool = {
            guard let myID = self.localNodeID,
                  let leaderID = leaderNodeID else { return false }
            return myID == leaderID
        }()
        
        var totalMemoryCalc = 0
        
        for peer in newPeers {
            if let memString = peer["unified_memory"] as? String {
                let memNumber = memString.components(separatedBy: " ").first ?? "0"
                let memoryInt = Int(memNumber) ?? 0
                
                totalMemoryCalc += memoryInt
            }
        }

        DispatchQueue.main.async {
            self.totalPeers = total
            self.peers = newPeers
            self.leaderNodeID = leaderNodeID
            self.isLeader = leaderFlag
            self.totalMemory = totalMemoryCalc

            let now = Date()
            for peer in newPeers {
                guard let id = peer["node_id"] as? String,
                    let telemetry = peer["telemetry"] as? [String: Any] else { continue }

                self.recordTelemetry(nodeID: id, metric: "gpu", rawString: telemetry["gpu"] as? String, time: now)
                self.recordTelemetry(nodeID: id, metric: "bw", rawString: telemetry["bw"] as? String, time: now)
            }
        }
    }

    // Function to grab and record each node's telemetry data to this node's telemetry tracker
    private func recordTelemetry(nodeID: String, metric: String, rawString: String?, time: Date) {
        guard let raw = rawString else { return }

        let cleanString = raw.replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: " GB", with: "")

        guard let value = Double(cleanString) else { return }
        
        let point = TelemetryPoint(timestamp: time, value: value)
        
        var metrics = telemetryHistory[nodeID] ?? [:]
        var points = metrics[metric] ?? []

        points.append(point)

        if points.count > 60 { 
            points.removeFirst() 
        }

        metrics[metric] = points
        telemetryHistory[nodeID] = metrics
    }
    
    //    func update(from json: [String: Any]) {
    //        DispatchQueue.main.async {
    //        self.totalPeers = json["total_peers"] as? Int ?? 0
    //        self.peers = json["peers"] as? [[String: Any]] ?? []
    //        }
    //
    //        // determine if this device is leader by locating our own entry
    //        if let me = self.peers.first(where: { ($0["is_self"] as? Bool) == true }) {
    //            self.isLeader = ((me["role"] as? String) == "leader")
    //        } else {
    //            // fallback for if we can't find ourselves, treat as peer
    //            self.isLeader = false
    //        }
    //
    //    }
    
    
    func updateThunderboltPorts(_ ports: [TBPort]) {
            DispatchQueue.main.async {
                self.thunderboltPorts = ports
            }
        }
}
