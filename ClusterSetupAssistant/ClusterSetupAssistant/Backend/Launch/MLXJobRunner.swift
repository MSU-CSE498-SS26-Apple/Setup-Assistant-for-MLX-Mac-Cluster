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

        if process?.isRunning == true {
            throw jobError("Job already running")
        }

        runningJobID = launch.job.jobID

        // Decode script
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

        // Locate embedded Python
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

        let pythonPath = pythonRoot
            .appendingPathComponent("lib/python3.12/site-packages")
            .path

        print("Launching MLX job:")
        print("  Job ID:", launch.job.jobID)
        print("  Rank:", launch.node.rank)
        print("  World Size:", launch.cluster.worldSize)

        let p = Process()
        p.executableURL = pythonExec
        p.arguments = ["-u", scriptURL.path] + launch.job.arguments

        // Base environment
        var env = ProcessInfo.processInfo.environment
        env["PYTHONHOME"] = pythonRoot.path
        env["PYTHONPATH"] = pythonPath

        // Distributed configuration
        if launch.cluster.worldSize > 1 {

            print("Launching in distributed ring mode")

            env["MLX_RANK"] = "\(launch.node.rank)"

            let hostfilePath = try writeHostfile(
                peers: launch.peers,
                basePort: launch.cluster.masterPort
            )

            env["MLX_HOSTFILE"] = hostfilePath

        } else {
            print("Launching in single-node mode (no distributed env)")
        }

        p.environment = env

        // Output piping
        let outputPipe = Pipe()
        p.standardOutput = outputPipe
        p.standardError = outputPipe

        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if let str = String(data: data, encoding: .utf8),
               !str.isEmpty {
                print("[MLX]", str, terminator: "")
            }
        }

        try p.run()
        process = p

        print("Started MLX job rank \(launch.node.rank)")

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

    // Hostfile writer for ring
    private func writeHostfile(
        peers: [PeerInfo],
        basePort: Int
    ) throws -> String {

        var hostEntries: [[String]] = []

        for (index, peer) in peers.enumerated() {

            guard let ip = peer.ipAddresses.first else {
                throw jobError("Peer \(peer.nodeID) missing IP address")
            }

            // Each rank listens on basePort + rank
            let entry = ["\(ip):\(basePort + index)"]
            hostEntries.append(entry)
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlx_hostfile_\(UUID().uuidString).json")

        let data = try JSONSerialization.data(
            withJSONObject: hostEntries,
            options: [.prettyPrinted]
        )

        try data.write(to: tempURL)

        print("Wrote hostfile to:", tempURL.path)
        print(String(data: data, encoding: .utf8) ?? "")

        return tempURL.path
    }

    private func jobError(_ message: String) -> NSError {
        NSError(
            domain: "MLXJobRunner",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

