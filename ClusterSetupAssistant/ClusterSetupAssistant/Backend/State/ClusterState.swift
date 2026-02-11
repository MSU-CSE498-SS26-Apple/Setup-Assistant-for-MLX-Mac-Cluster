////
////  ClusterState.swift
////  
////
////  Created by Amelia Marine on 2/5/26.
////
//
//import Foundation
//import Combine
//
//final class ClusterState: ObservableObject {
//
//    static let shared = ClusterState()
//
//    @Published var peers: [[String: Any]] = []
//    @Published var totalPeers: Int = 0
//
//    private init() {}
//
//    func update(from json: [String: Any]) {
//        DispatchQueue.main.async {
//            self.totalPeers = json["total_peers"] as? Int ?? 0
//            self.peers = json["peers"] as? [[String: Any]] ?? []
//
//        }
//    }
//}
