//
//  MLXJobRunner.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/12/26.
//

import Foundation

final class MLXJobRunner {

    private(set) var runningJobID: String?
    private var process: Process?

    func start(launch: MLXLaunchMessage) throws {

        // Prevent double start
        if process?.isRunning == true {
            throw jobError("Job already running")
        }

        runningJobID = launch.job.jobID

        // Decode script from base64
        guard let scriptData = Data(base64Encoded: launch.job.scriptBase64),
              let scriptString = String(data: scriptData, encoding: .utf8)
        else {
            throw jobError("Invalid scriptBase64")
        }

        // Write script to temp file
        let tempDir = FileManager.default.temporaryDirectory
        let scriptURL = tempDir.appendingPathComponent(
            "mlx_job_\(launch.job.jobID).py"
        )
        try scriptString.write(
            to: scriptURL,
            atomically: true,
            encoding: .utf8
        )

        // Locate embedded Python (framework-based, 3.12)
        guard let frameworksURL = Bundle.main.privateFrameworksURL else {
            throw jobError("Frameworks folder not found in bundle")
        }

        let pythonRoot = frameworksURL
            .appendingPathComponent("Python.framework/Versions/3.12")

        let pythonExec = pythonRoot
            .appendingPathComponent("bin/python3")

        guard FileManager.default.fileExists(atPath: pythonExec.path) else {
            throw jobError("Embedded python not found at \(pythonExec.path)")
        }

        // Build distributed host configuration
        let startingPort = 32323
        let peers = launch.peers

        var hosts: [[String]] = []

        for (rank, peer) in peers.enumerated() {
            guard let ip = peer.ipAddresses.first else {
                throw jobError("Peer missing IP address")
            }

            let port = startingPort + rank
            hosts.append(["\(ip):\(port)"])
        }

        // Public MLX expects a JSON OBJECT with "hosts"
        let distributedConfig: [String: Any] = [
            "hosts": hosts
        ]

        let configData = try JSONSerialization.data(
            withJSONObject: distributedConfig,
            options: []
        )
        let configJSON = String(data: configData, encoding: .utf8)!

        print("MLX_DISTRIBUTED_CONFIG:", configJSON)
        print("Launching rank:", launch.node.rank)

        // Configure process
        let p = Process()
        p.executableURL = pythonExec

        // Plain python execution (NOT mlx.launch)
        p.arguments = ["-u", scriptURL.path] + launch.job.arguments

        // Environment
        var env = ProcessInfo.processInfo.environment

        env["PYTHONHOME"] = pythonRoot.path
        env["PYTHONPATH"] = pythonRoot
            .appendingPathComponent("lib/python3.12/site-packages")
            .path

        // MLX distributed environment
        env["MLX_DISTRIBUTED_CONFIG"] = configJSON
        env["MLX_RANK"] = "\(launch.node.rank)"
        env["MLX_WORLD_SIZE"] = "\(launch.cluster.worldSize)"
        env["MLX_RING_VERBOSE"] = "1"

        p.environment = env

        // Live output streaming
        let outputPipe = Pipe()
        p.standardOutput = outputPipe
        p.standardError = outputPipe

        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty,
               let str = String(data: data, encoding: .utf8) {
                print("[MLX]", str, terminator: "")
            }
        }

        try p.run()
        process = p

        print(
            "Started MLX job \(launch.job.jobID) "
            + "rank \(launch.node.rank)"
        )

        p.terminationHandler = { proc in
            print("\nMLX job finished with code:", proc.terminationStatus)
        }
    }

    func stop(jobID: String? = nil) {
        guard let proc = process else { return }

        print("Stopping MLX job:", jobID ?? runningJobID ?? "unknown")

        proc.terminate()

        process = nil
        runningJobID = nil
    }

    private func jobError(_ message: String) -> NSError {
        NSError(
            domain: "MLXJobRunner",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
