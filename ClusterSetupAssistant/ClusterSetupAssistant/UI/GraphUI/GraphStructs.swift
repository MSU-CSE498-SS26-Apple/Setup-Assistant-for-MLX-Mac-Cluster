//
//  GraphUIStructs.swift
//  ClusterSetupAssistant
//
//  Created by Anika Balakrishnan on 2/6/26.
//

import Foundation
import SwiftUI

struct Graph {
    var nodes: [Node]
    var edges: [Edge]

    
    func node(with uuid: UUID) -> Node {
        // ! means node must be valid, change this later
        nodes.first { $0.id == uuid }!
    }

    // resolve edge in to concrete coordinates
    func resolve(_ edge: Edge) -> ResolvedEdge {
        let s = node(with: edge.source)
        let d = node(with: edge.destination)
        // use extention to find the center of the nodes to connect the edges
        let sPoint = s.frame[.center]
        let dPoint = d.frame[.center]
        // return drawable edge
        return ResolvedEdge(from: sPoint, to: dPoint)
    }
    
    func missingRingEdges() -> [ResolvedEdge] {
        let n = nodes.count
        guard n > 1 else { return [] }

        func key(_ a: UUID, _ b: UUID) -> String {
            [a.uuidString, b.uuidString].sorted().joined(separator: "|")
        }
        let existing = Set(edges.map { key($0.source, $0.destination) })

        let pairCount = n == 2 ? 1 : n
        var missing: [ResolvedEdge] = []
        for i in 0..<pairCount {
            let a = nodes[i]
            let b = nodes[(i + 1) % n]
            if !existing.contains(key(a.id, b.id)) {
                missing.append(ResolvedEdge(from: a.frame[.center], to: b.frame[.center]))
            }
        }
        return missing
    }
}

// ready to draw edge
struct ResolvedEdge {
    var from: CGPoint
    var to: CGPoint
}

// extention that helps pick an anchor point
extension CGRect {
    subscript(_ point: UnitPoint) -> CGPoint {
        return .init(
            x: minX + point.x * width,
            y: minY + point.y * height)
    }
}

struct OldNode: Identifiable {
    var id: UUID = UUID()
    var title: String
    var frame: CGRect
}

struct OldEdge: Identifiable {
    var id: UUID = UUID()
    var source: Node.ID
    var destination: Node.ID
}

struct Node: Codable, Identifiable {
    var id: UUID { hostUUID }
    var index: Int
    let hostUUID: UUID
    let ip: String
    let name: String
    let modelName: String
    let wifiConnected: Bool
    let wifiMAC: String?
    let wifiSSID: String?
    
    var frame: CGRect
    
}

struct Edge: Codable, Identifiable {
    var id: UUID = UUID()
    let source: Node.ID
    let destination: Node.ID
    let type: String
    let weight: Int
}

