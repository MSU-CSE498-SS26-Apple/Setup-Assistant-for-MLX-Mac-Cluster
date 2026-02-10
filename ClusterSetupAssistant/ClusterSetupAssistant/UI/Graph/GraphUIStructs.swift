////
////  GraphUIStructs.swift
////  ClusterSetupAssistant
////
////  Created by Anika Balakrishnan on 2/6/26.
////
//
//import Foundation
//import SwiftUI
//
//struct Graph {
//    var nodes: [Node]
//    var edges: [Edge]
//
//    
//    func node(with uuid: String) -> Node {
//        // ! means node must be valid, change this later
//        nodes.first { $0.hostUUID == uuid }!
//    }
//
//    // resolve edge in to concrete coordinates
//    func resolve(_ edge: Edge) -> ResolvedEdge {
//        let s = node(with: edge.source)
//        let d = node(with: edge.destination)
//        // use extention to find the center of the nodes to connect the edges
//        let sPoint = s.frame[.center]
//        let dPoint = d.frame[.center]
//        // return drawable edge
//        return ResolvedEdge(from: sPoint, to: dPoint)
//    }
//}
//
//// ready to draw edge
//struct ResolvedEdge {
//    var from: CGPoint
//    var to: CGPoint
//}
//
//// extention that helps pick an anchor point
//extension CGRect {
//    subscript(_ point: UnitPoint) -> CGPoint {
//        return .init(
//            x: minX + point.x * width,
//            y: minY + point.y * height)
//    }
//}
//
//struct OldNode: Identifiable {
//    var id: UUID = UUID()
//    var title: String
//    var frame: CGRect
//    // optional image arg
//    var imageName: String? = "studio_transparent"
//}
//
//struct OldEdge: Identifiable {
//    var id: UUID = UUID()
//    var source: Node.ID
//    var destination: Node.ID
//}
//
//struct Node: Codable, Identifiable {
//    var id: String { hostUUID }
//    var index: Int
//    let hostUUID: String
//    let ip: String
//    let name: String
//    let wifiConnected: Bool
//    let wifiMAC: String?
//    let wifiSSID: String?
//    
//    var frame: CGRect
//    // optional image arg
//    var imageName: String? = "mac-studio-2025"
//    
//}
//
//struct Edge: Codable, Identifiable {
//    var id: UUID = UUID()
//    let source: Node.ID
//    let destination: Node.ID
//    let type: String
//    let weight: Int
//}
//
