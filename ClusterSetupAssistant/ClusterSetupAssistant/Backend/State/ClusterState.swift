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
    
    
  private init() {}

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
    func update(from json: [String: Any]) {
        // pull values out first
        let total = json["total_peers"] as? Int ?? 0
        let newPeers = json["peers"] as? [[String: Any]] ?? []

        // determine role from the new peers list
        let leaderFlag: Bool = {
            if let me = newPeers.first(where: { ($0["is_self"] as? Bool) == true }) {
                return (me["role"] as? String) == "leader"
            }
            return false
        }()

        // publish everything on main
        DispatchQueue.main.async {
            self.totalPeers = total
            self.peers = newPeers
            self.isLeader = leaderFlag
        }
    }
}
