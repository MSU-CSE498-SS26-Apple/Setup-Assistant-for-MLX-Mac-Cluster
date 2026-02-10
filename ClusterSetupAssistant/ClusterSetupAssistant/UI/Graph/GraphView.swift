////
////  GraphView.swift
////  ClusterSetupAssistant
////
////  Created by Anika and added by Amelia on 2/9/26.
////
//
//import SwiftUI
//
//struct NodeView: View {
//    var node: Node
//
//    var body: some View {
//        ZStack {
//            // use image if there is one
//            // right now there should always been one, i set the default to a mac studio
//            if let imageName = node.imageName {
//                VStack {
//                    Image(imageName)
//                        .resizable()
//                        .aspectRatio(contentMode: .fit)
//                        .frame(width: node.frame.width, height: node.frame.height)
//                        .clipShape(RoundedRectangle(cornerRadius: 8))
//                    Text(node.name)
//                }
//                
//            } else {
//                Rectangle()
//                    .fill(Color.blue)
//                    .frame(width: node.frame.width, height: node.frame.height)
//                    .overlay { Text(node.name) }
//            }
//        }
//        .frame(width: node.frame.width, height: node.frame.height)
//    }
//}
//
//struct Edgeview: View {
//    var edge: ResolvedEdge
//    
//    // draws line between 2 points
//    var body: some View {
//        Path { p in
//            p.move(to: edge.from)
//            p.addLine(to: edge.to)
//        }
//        .stroke(Color.accentColor, lineWidth: 2)
//    }
//}
//
////struct GraphView: View {
////    var graph: Graph
////
////    var body: some View {
////        ZStack(alignment: .topLeading) {
////            Color.clear
////            // draw edges first so theyre behind the nodes
////            ForEach(graph.edges) { edge in
////                let resolved = graph.resolve(edge)
////                Edgeview(edge: resolved)
////            }
////            ForEach(graph.nodes) { node in
////                NodeView(node: node)
////                    .offset(x: node.frame.minX, y: node.frame.minY)
////            }
////        }
////    }
////}
//
////func CircularGraph(nodeCount: Int, radius: CGFloat = 120) -> Graph {
////
////    // set center of the graph
////    let center = CGPoint(x: radius + 150, y: radius)
////    let nodeSize = CGSize(width: 100, height: 40)
////
////    var nodes: [OldNode] = []
////
////    // calculate coordinates,  degrees of full circle/number of nodes
////    for i in 0..<nodeCount {
////        let angle = 2 * .pi * CGFloat(i) / CGFloat(nodeCount)
////
////        let x = center.x + radius * cos(angle) - nodeSize.width / 2
////        let y = center.y + radius * sin(angle) - nodeSize.height / 2
////
////        // create nodes with the calculated coordinates
////        let node = OldNode(
////            title: "Node \(i + 1)",
////            frame: CGRect(origin: CGPoint(x: x, y: y), size: nodeSize)
////        )
////
////        nodes.append(node)
////    }
////    var result = Graph(nodes:nodes, edges: [])
////
////    if (nodeCount >= 2){
////        result.edges.append(
////            .init(source: result.nodes[0].id,
////                  destination: result.nodes[1].id
////                 )
////        )
////    }
////
////    return result
////}
//
//func AssignFinalGraph(graph: GraphModel) -> Graph {
//    let radius = CGFloat(120)
//    let center = CGPoint(x: radius + 150, y: radius)
//    let nodeSize = CGSize(width: 100, height: 40)
//    
//    let nodeCount = graph.nodes.count
//    
//    var nodes: [Node] = []
//    var edges: [Edge] = []
//    
//    var currNodeCount = Int(0)
//    
//    for node in graph.nodes {
//        let angle = 2 * .pi * CGFloat(currNodeCount) / CGFloat(nodeCount)
//        
//        let x = center.x + radius * cos(angle) - nodeSize.width / 2
//        let y = center.y + radius * sin(angle) - nodeSize.height / 2
//            
//        let newNode = Node(
//            index: currNodeCount,
//            hostUUID: node.hostUUID,
//            ip: node.ip,
//            name: node.name,
//            wifiConnected: node.wifiConnected ?? false,
//            wifiMAC: node.wifiMAC,
//            wifiSSID: node.wifiSSID,
//            frame: CGRect(origin: CGPoint(x: x, y: y), size: nodeSize)
//        )
//        
//        nodes.append(newNode)
//        currNodeCount = currNodeCount + 1
//        
//    }
//    
//    for edge in graph.edges {
//        let sourceNode = nodes[edge.from]
//        let destNode = nodes[edge.to]
//        let newEdge = Edge(source: sourceNode.id, destination: destNode.id, type: edge.type, weight: edge.weight)
//        
//        edges.append(newEdge)
//    }
//    
//    
//    
//    let result = Graph(nodes:nodes, edges: edges)
//    
//    return result
//    
//}
