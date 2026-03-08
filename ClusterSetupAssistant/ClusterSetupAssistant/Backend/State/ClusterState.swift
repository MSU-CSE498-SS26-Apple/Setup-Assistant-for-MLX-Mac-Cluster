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
    @Published var leaderMemory: Int = 0
    @Published var totalMemory: Int = 0
    @Published var thunderboltPorts: [TBPort] = []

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

        DispatchQueue.main.async {
            self.totalPeers = total
            self.peers = newPeers
            self.leaderNodeID = leaderNodeID
            self.isLeader = leaderFlag
        }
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
    
    func setLeaderStorage(storage: Int)
    {
        DispatchQueue.main.async {
            self.leaderMemory = storage
            
            // display only the leader's memory for now
            self.totalMemory = storage
        }
    }
    
    func updateThunderboltPorts(_ ports: [TBPort]) {
            DispatchQueue.main.async {
                self.thunderboltPorts = ports
            }
        }
}
