//
//  PythonEnvironment.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 3/12/26.
//

import Foundation
import Observation

@Observable
final class PythonEnvironment {

    // MARK: State

    private(set) var installations: [PythonInterpreter] = []
    private(set) var isDiscovering = false

    var selectedInterpreter: PythonInterpreter? {
        didSet {
            guard let interpreter = selectedInterpreter else { return }
            onInterpreterChanged(interpreter)
        }
    }

    init() {
        Task {
            await discoverInterpreters()
        }
    }

    // MARK: Discovery

    @MainActor
    func discoverInterpreters() async {
        isDiscovering = true
        defer { isDiscovering = false }

        async let found = PythonInterpreterDiscovery().discover()
    
        installations = await found
        
        if selectedInterpreter == nil {
            selectedInterpreter = installations.first
        }
    }

    private func onInterpreterChanged(_ interpreter: PythonInterpreter) {
        print("Selected: \(interpreter.displayName)")
    }
}
