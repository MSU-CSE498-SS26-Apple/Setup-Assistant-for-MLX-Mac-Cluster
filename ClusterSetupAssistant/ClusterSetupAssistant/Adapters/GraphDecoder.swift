//
//  GraphDecoder.swift
//  
//
//  Created by Amelia Marine on 2/7/26.
//

import Foundation

enum GraphDecoder {

    static func decodeAndApply(_ json: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: json)
            let graph = try JSONDecoder().decode(GraphModel.self, from: data)

            GraphState.shared.update(graph: graph)

        } catch {
            print("Graph decode failed:", error)
            GraphState.shared.fail(error)
        }
    }
}
