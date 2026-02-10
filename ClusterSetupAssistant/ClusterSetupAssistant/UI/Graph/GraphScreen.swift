//
//  GraphScreen.swift
//  
//
//  Created by Amelia Marine on 2/9/26.
//

import SwiftUI
//
//struct GraphScreen: View {
//    @ObservedObject private var graphState = GraphState.shared
//
//    var body: some View {
//        VStack {
//            if let model = graphState.graph {
//                let graph = AssignFinalGraph(graph: model)
//
//                GraphView(graph: graph)
//                    .padding(.top, 40)
//
//            } else if let error = graphState.lastError {
//                VStack(spacing: 12) {
//                    Text("Failed to build graph")
//                        .font(.headline)
//                    Text(error)
//                        .foregroundColor(.red)
//                }
//
//            } else {
//                ProgressView("Building cluster graph…")
//            }
//        }
//        .navigationTitle("Cluster Graph")
//        .frame(maxWidth: .infinity, maxHeight: .infinity)
//    }
//}
