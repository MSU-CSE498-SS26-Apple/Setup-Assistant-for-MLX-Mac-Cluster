//
//  RuntimeManager.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/13/26.
//

import Foundation

final class RuntimeManager {
    
    static let shared = RuntimeManager()
    
    private init() {}
    
    // Path to bundled python inside app bundle
    var bundledPythonPath: String? {
        guard let frameworksPath = Bundle.main.privateFrameworksPath else { return nil }
        return frameworksPath + "/Python.framework/Versions/3.12/bin/python3"
    }

    
    var venvPath: String? {
        guard let resourcePath = Bundle.main.resourcePath else { return nil }
        return resourcePath + "/venv"
    }
    
    func ensureEnvironment() throws {
        guard let python = bundledPythonPath,
              FileManager.default.fileExists(atPath: python) else {
            throw RuntimeError.bundleMissing
        }

        print("Bundled python found at:", python)

        // Verify MLX is importable
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-c", "import mlx"]

        let pipe = Pipe()
        process.standardError = pipe

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errorOutput = String(
                data: pipe.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            ) ?? ""

            print("MLX import failed:", errorOutput)
            throw RuntimeError.bundleMissing
        }

        print("MLX verified inside bundled Python")
    }


    
    enum RuntimeError: Error {
        case bundleMissing
    }
}
