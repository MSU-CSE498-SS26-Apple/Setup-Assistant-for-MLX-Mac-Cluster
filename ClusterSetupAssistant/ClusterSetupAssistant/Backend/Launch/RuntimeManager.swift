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

    // Use system python via env
    private func pythonExecutableURL() throws -> URL {

        let condaPath = "/opt/anaconda3/bin/python3"

        if FileManager.default.fileExists(atPath: condaPath) {
            return URL(fileURLWithPath: condaPath)
        }

        throw runtimeError("""
        Could not find Conda Python at:
        \(condaPath)

        Install MLX into system python or configure path.
        """)
    }


    func ensureEnvironment() throws {

        let pythonExec = try pythonExecutableURL()


        print("Validating system Python + MLX...")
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
                MLX not found.
                Make sure python3 and mlx are installed:
                pip3 install mlx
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
        NSError(domain: "RuntimeManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: message])
    }
}
