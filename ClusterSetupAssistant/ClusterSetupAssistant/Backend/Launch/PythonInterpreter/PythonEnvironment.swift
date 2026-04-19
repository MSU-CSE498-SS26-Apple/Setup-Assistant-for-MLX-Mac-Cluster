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
    private(set) var isCheckingMLX = false

    var selectedInterpreter: PythonInterpreter? {
        didSet {
            guard let interpreter = selectedInterpreter else { return }
            
            storedPythonPath = interpreter.resolvedExecutablePath
            onInterpreterChanged(interpreter)
        }
    }
    
    var hasMLXAvailable: Bool {
        installations.contains { $0.mlxAvailable }
    }
        
    var interpretersWithMLX: [PythonInterpreter] {
        installations.filter { $0.mlxAvailable }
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

        async let found = PythonInterpreterDiscovery().discoverWithMLX()
    
        installations = await found
        await refreshMLXStatus()
        
        if selectedInterpreter == nil {
            selectedInterpreter = storedPythonPath.isEmpty ?
                installations.first{ $0.mlxAvailable } ?? installations.first :
                installations.first{ $0.resolvedExecutablePath == storedPythonPath} ?? installations.first
        }
    }
    
    @MainActor
    func refreshMLXStatus() async {
        isCheckingMLX = true
        defer { isCheckingMLX = false }
        
        let discovery = PythonInterpreterDiscovery()
        let updatedInterpreters = discovery.checkMLXForInterpreters(self.installations)

        installations = updatedInterpreters
        
        if let selected = selectedInterpreter, !selected.mlxAvailable {
            if let mlxInterpreter = installations.first(where: { $0.mlxAvailable }) {
                selectedInterpreter = mlxInterpreter
            }
        }
    }
    
    @MainActor
    func checkMLXForInterpreter(_ interpreter: PythonInterpreter) async -> PythonInterpreter {
        let discovery = PythonInterpreterDiscovery()
        let (available, version) = discovery.checkMLX(at: interpreter.resolvedExecutablePath)
        return interpreter.withMLXInfo(available: available, version: version)
    }


    private func onInterpreterChanged(_ interpreter: PythonInterpreter) {
        print("Selected: \(interpreter.displayName)")
        print("MLX Status: \(interpreter.mlxStatusText)")
    }
    
    func refreshIfNeeded() {
        guard !isDiscovering else { return }
        
        Task {
            await discoverInterpreters()
        }
    }
    
}
