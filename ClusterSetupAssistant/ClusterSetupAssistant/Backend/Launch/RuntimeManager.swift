//
//  RuntimeManager.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/13/26.
//

import Foundation

final class RuntimeManager {

    static var shared: RuntimeManager!

    private let jobRunner: MLXJobRunner
    private let pythonEnvironment: PythonEnvironment

    init(pythonEnvironment: PythonEnvironment) {
        self.pythonEnvironment = pythonEnvironment
        self.jobRunner = MLXJobRunner(pythonEnvironment: pythonEnvironment)
    }
    

    private func pythonHasMLX(path: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-c", "import mlx"]

        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe

        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    func pythonExecutableURL() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let venvPath = "\(home)/csa-env/bin/python"

        if FileManager.default.fileExists(atPath: venvPath),
           pythonHasMLX(path: venvPath) {
            print("Using CSA virtual environment python:", venvPath)
            return URL(fileURLWithPath: venvPath)
        }

        print("CSA venv not usable, falling back to login shell resolution")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["bash", "-lc", "which python3"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()

        guard
            process.terminationStatus == 0,
            let path = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !path.isEmpty
        else {
            throw runtimeError("Could not resolve python3")
        }

        print("Resolved python3 via login shell:", path)

        return URL(fileURLWithPath: path)
    }
    
    func ensureEnvironment() throws {
        let pythonExec = try pythonExecutableURL()

        print("Validating Python + MLX...")
        print("Using:", pythonExec.path)

        let process = Process()
        process.executableURL = pythonExec
        process.arguments = [
            "-c",
            "import sys; import mlx; print(sys.executable); print('MLX OK')"
        ]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        process.waitUntilExit()

        let output = String(
            data: pipe.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""

        if process.terminationStatus != 0 {
            print("Python/MLX validation failed:")
            print(output)
            throw runtimeError("""
                MLX not found in this python.
                Install with:
                pip install mlx
                """)
        }

        print("Python/MLX validation success:")
        print(output)
    }

    func launch(_ launch: MLXLaunchMessage) throws {
        try ensureEnvironment()
        try jobRunner.start(launch: launch)
    }   

    func stop(jobID: String) {
        jobRunner.stop()
    }

    func currentJobID() -> String? {
        return jobRunner.runningJobID
    }

    private func runtimeError(_ message: String) -> NSError {
        NSError(domain: "RuntimeManager", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
