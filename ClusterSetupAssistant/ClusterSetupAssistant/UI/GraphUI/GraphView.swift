//
//  GraphView.swift
//  ClusterSetupAssistant
//
//  Created by Anika Balakrishnan on 2/16/26.
//

import SwiftUI

struct NodeView: View {
    let node: Node
    
    private let size: CGFloat = 1.2
    private let circleSize: CGFloat = 120 /// diameter of the glass circle
    private let imageSize: CGFloat = 80   /// inner image size

    var body: some View {
        ZStack (alignment: .bottom){
            ZStack {
                /// Circle / glass behind node
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: circleSize * size, height: circleSize * size)
                    .glassEffectWithFallback()
                
                /// Node image
                Image(nsImage: NSImage(named: MacIdentifier.identifier[node.modelName]?[1] ?? "Mac Studio") ?? NSImage(named: "Mac Studio")!)
                    .resizable()
                    .scaledToFit()
                    .frame(width: imageSize * size, height: imageSize * size)
            }
            .frame(width: circleSize * size)
            
            Text(node.name)
                .font(.system(size: 11 * size))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(8)
                .glassEffectWithFallback()
                .offset(x: 0, y: 14)
        
        }
    }
}



struct Edgeview: View {
    var edge: ResolvedEdge
    
    /// Draws line between 2 points
    var body: some View {
        Path { p in
            p.move(to: edge.from)
            p.addLine(to: edge.to)
        }
        .stroke(Color.accentColor, lineWidth: 2)
    }
}


struct MissingEdgeView: View {
    var edge: ResolvedEdge

    var body: some View {
        Path { p in
            p.move(to: edge.from)
            p.addLine(to: edge.to)
        }
        .stroke(
            Color.red.opacity(0.5),
            style: StrokeStyle(lineWidth: 2, dash: [8, 5])
        )
    }
}

struct GraphView: View {
    /// Connects to graph backend code
    var graph: Graph
    
    var body: some View {
        
        ZStack(alignment: .topLeading) {
            Color.clear
            /// Missing ring edges - wait to test in lab
            ForEach(Array(graph.missingRingEdges().enumerated()), id: \.offset) { _, edge in
                MissingEdgeView(edge: edge)
            }
            
            /// draw edges first so theyre behind the nodes
            ForEach(graph.edges) { edge in
                let resolved = graph.resolve(edge)
                Edgeview(edge: resolved)
            }
            ForEach(graph.nodes) { node in
                NodeView(node: node)
                    .offset(x: node.frame.midX - (120 * 1.2) / 2, y: node.frame.midY - (120 * 1.2) / 2)
            }
        }
    }
}
