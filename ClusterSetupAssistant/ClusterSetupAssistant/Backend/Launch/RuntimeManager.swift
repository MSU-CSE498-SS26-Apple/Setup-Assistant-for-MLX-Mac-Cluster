//
//  RuntimeManager.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/13/26.
//

import Foundation

final class RuntimeManager {

    static let shared = RuntimeManager()

    private let jobRunner = MLXJobRunner()
    private init() {}

    private func pythonExecutableURL() throws -> URL {
        guard let frameworksURL = Bundle.main.privateFrameworksURL else {
            throw runtimeError("Frameworks folder not found in bundle")
        }

        let pythonExec = frameworksURL
            .appendingPathComponent("Python.framework/Versions/3.12/bin/python3")

        guard FileManager.default.fileExists(atPath: pythonExec.path) else {
            throw runtimeError("Embedded python not found at \(pythonExec.path)")
        }

        return pythonExec
    }

    func ensureEnvironment() throws {
        let pythonExec = try pythonExecutableURL()

        print("Found embedded python at:")
        print(pythonExec.path)

        let process = Process()
        process.executableURL = pythonExec
        process.arguments = ["-c", "import mlx; print('MLX OK')"]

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
            throw runtimeError("MLX not importable")
        }

        print("Embedded MLX validation success:")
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
        NSError(domain: "RuntimeManager", code: 1,
                userInfo: [NSLocalizedDescriptionKey: message])
    }
}
