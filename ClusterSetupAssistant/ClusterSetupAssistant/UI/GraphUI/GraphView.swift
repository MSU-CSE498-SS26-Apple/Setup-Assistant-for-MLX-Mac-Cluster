//
//  GraphView.swift
//  ClusterSetupAssistant
//
//  Created by Anika Balakrishnan on 2/16/26.
//

import SwiftUI

struct NodeView: View {
    let node: Node
    var body: some View {
        ZStack{
            VStack(spacing: 4) {
                nodeImage
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: node.frame.width, height: node.frame.height)
                Text(node.name)
            }
            .padding(8)
        }.frame(width: node.frame.width, height: node.frame.height)
    }

    private var nodeImage: Image {
        if NSImage(named: node.modelName) != nil {
            return Image(node.modelName)
        } else {
            return Image("Mac13,2")
        }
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
