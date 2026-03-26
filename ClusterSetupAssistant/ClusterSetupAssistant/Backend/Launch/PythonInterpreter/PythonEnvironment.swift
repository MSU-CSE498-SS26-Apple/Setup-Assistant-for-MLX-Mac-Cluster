//
//  PythonEnvironment.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 3/12/26.
//

import Foundation
import Observation
import SwiftUI

@Observable
final class PythonEnvironment {
    @ObservationIgnored
    @AppStorage("selectedPython.path") private var storedPythonPath: String = ""

    // MARK: State

    private(set) var installations: [PythonInterpreter] = []
    private(set) var isDiscovering = false

    var selectedInterpreter: PythonInterpreter? {
        didSet {
            guard let interpreter = selectedInterpreter else { return }
            
            storedPythonPath = interpreter.resolvedExecutablePath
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
            selectedInterpreter = storedPythonPath.isEmpty ? installations.first : installations.first{ $0.resolvedExecutablePath == storedPythonPath}
        }
    }

    private func onInterpreterChanged(_ interpreter: PythonInterpreter) {
        print("Selected: \(interpreter.displayName)")
    }
}
