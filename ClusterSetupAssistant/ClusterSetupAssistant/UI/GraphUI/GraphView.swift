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
