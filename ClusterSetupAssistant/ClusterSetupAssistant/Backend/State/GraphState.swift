//
//  GraphState.swift
//  
//
//  Created by Amelia Marine on 2/6/26.
//

import Foundation
import Combine

final class GraphState: ObservableObject {
    static let shared = GraphState()

    @Published var graph: GraphModel? = nil
    @Published var lastError: String? = nil

    private init() {}

    func update(graph: GraphModel) {
        DispatchQueue.main.async {
            self.graph = graph
            self.lastError = nil
        }
        print("GraphState updated, Nodes:", graph.nodes.count)
    }

    func fail(_ error: Error) {
        DispatchQueue.main.async {
            self.lastError = error.localizedDescription
            self.graph = nil
        }
    }
}

