//
//  GraphView.swift
//  ClusterSetupAssistant
//
//  Created by Anika Balakrishnan on 2/16/26.
//

import SwiftUI

struct NodeView: View {
    var node: Node

    var body: some View {
        ZStack {
                
            // use image if there is one
            // right now there should always been one, i set the default to a mac studio
            VStack{
                if let imageName = node.imageName {
                    Image(imageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: node.frame.width, height: node.frame.height)
                    Text(node.name)
                
                } else {
                    Rectangle()
                        .fill(Color.blue)
                        .frame(width: node.frame.width, height: node.frame.height)
                    Text(node.name)
                }
                }
                .padding(8)
                
        }
        .frame(width: node.frame.width, height: node.frame.height)
    }
    
}



struct Edgeview: View {
    var edge: ResolvedEdge
    
    // draws line between 2 points
    var body: some View {
        Path { p in
            p.move(to: edge.from)
            p.addLine(to: edge.to)
        }
        .stroke(Color.accentColor, lineWidth: 2)
    }
}


struct GraphView: View {
    // connects to graph backend code
    var graph: Graph
    
    private var edgesToDraw: [Edge] {
        if !graph.edges.isEmpty {
            return graph.edges
        }
        
        // old style: zip nodes sequentially + loop back to first
        var fakeEdges: [Edge] = []
        let nodeCount = graph.nodes.count
        guard nodeCount > 1 else { return [] }
        
        for i in 0..<nodeCount {
            let next = (i + 1) % nodeCount
            let edge = Edge(
                source: graph.nodes[i].id,
                destination: graph.nodes[next].id,
                type: "fake",
                weight: 1
            )
            fakeEdges.append(edge)
        }
        return fakeEdges
    }
    
    var body: some View {
        
        ZStack(alignment: .topLeading) {
            Color.clear
            // draw edges first so theyre behind the nodes
            ForEach(graph.edges) { edge in
                let resolved = graph.resolve(edge)
                Edgeview(edge: resolved)
            }
            ForEach(graph.nodes) { node in
                NodeView(node: node)
                    .offset(x: node.frame.minX, y: node.frame.minY)
            }
        }
    }
}
