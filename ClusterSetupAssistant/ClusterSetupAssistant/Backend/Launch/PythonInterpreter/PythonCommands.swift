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
                        HStack {
                            if interpreter.mlxCheckCompleted {
                                if interpreter.mlxAvailable {
                                    Image(systemName: "checkmark.circle.fill")
                                }
                                else {
                                    Image(systemName: "xmark.circle.fill")
                                }
                            }
                            
                            Spacer()
                            
                            Text("Python \(interpreter.version) – \(interpreter.installRoot)")
                        }
                            .tag(Optional(interpreter))
                            .help(interpreter.mlxCheckCompleted ?
                                  (interpreter.mlxAvailable ?
                                   "MLX \(interpreter.mlxVersion ?? "installed") is available" :
                                   "MLX is not installed in this interpreter") :
                                  "Checking MLX availability...")

                        
                    }
                }
                .pickerStyle(.inline)
            }
            
            Divider()
            
            Button("Refresh Interpreters and MLX installations") {
                let _ = pythonEnvironment.refreshIfNeeded()
            }
        }
    }
}
