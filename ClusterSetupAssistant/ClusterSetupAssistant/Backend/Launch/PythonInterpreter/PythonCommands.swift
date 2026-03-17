//
//  PythonCommands.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 3/12/26.
//

import SwiftUI

/// Python menu bar commands
struct PythonCommands: Commands {

    @Bindable var pythonEnvironment: PythonEnvironment

    var body: some Commands {
        CommandMenu("Python") {
            if pythonEnvironment.installations.isEmpty {
                Text("No interpreters found")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Interpreter", selection: $pythonEnvironment.selectedInterpreter) {
                    ForEach(pythonEnvironment.installations, id: \.self) { interpreter in
                        Text("Python \(interpreter.version) – \(interpreter.installRoot)")
                            .tag(Optional(interpreter))
                    }
                }
                .pickerStyle(.inline)
            }
        }
    }
}
