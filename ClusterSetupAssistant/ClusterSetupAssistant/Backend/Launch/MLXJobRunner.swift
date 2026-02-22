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
            print("Existing MLX job running - stopping it")
            stop()
        }

        runningJobID = launch.job.jobID

        // Decode script
        guard let scriptData = Data(base64Encoded: launch.job.scriptBase64),
              let scriptString = String(data: scriptData, encoding: .utf8)
        else {
            throw jobError("Invalid scriptBase64")
        }

        let jobFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlx_job_\(launch.job.jobID)")

        try FileManager.default.createDirectory(
            at: jobFolder,
            withIntermediateDirectories: true
        )

        // Write all assets
        for asset in launch.job.assets {

            let fileURL = jobFolder.appendingPathComponent(asset.relativePath)

            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            guard let data = Data(base64Encoded: asset.base64Data) else {
                throw jobError("Invalid base64 asset")
            }

            try data.write(to: fileURL)
        }

        // Script path inside reconstructed folder
        let scriptURL = jobFolder.appendingPathComponent(
            launch.job.scriptName
        )


        print("Launching MLX job:")
        print("  Job ID:", launch.job.jobID)
        print("  Rank:", launch.node.rank)
        print("  World Size:", launch.cluster.worldSize)

        print("Launching MLX job in Terminal...")

        let pythonExec = try RuntimeManager.shared.pythonExecutableURL()

        // ---- Environment Setup ----
        var envExports: [String] = []

        if launch.cluster.worldSize > 1 {

            print("Launching in distributed ring mode")

            let basePort = 32323

            let hostfilePath = try writeHostfile(
                peers: launch.peers,
                basePort: basePort
            )

            envExports.append("export MLX_RANK=\(launch.node.rank)")
            envExports.append("export MLX_HOSTFILE=\"\(hostfilePath)\"")
            envExports.append("export MLX_RING_VERBOSE=1")
        }

        // ---- Build Shell Script ----
        let shellURL = jobFolder.appendingPathComponent("run.sh")

        let scriptArgs = launch.job.arguments
            .map { "\"\($0)\"" }
            .joined(separator: " ")

        let shellScript = """
        #!/bin/bash

        cd "\(jobFolder.path)"

        \(envExports.joined(separator: "\n"))

        echo " MLX Job Starting"
        echo " Rank: \(launch.node.rank)"
        echo " World Size: \(launch.cluster.worldSize)"

        "\(pythonExec.path)" -u "\(scriptURL.path)" \(scriptArgs)

        echo
        echo " Job Finished"
        echo
        echo "Press any key to close..."
        read -n 1
        """

        try shellScript.write(to: shellURL, atomically: true, encoding: .utf8)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: shellURL.path
        )

        // ---- Open in Terminal ----
        let terminalProcess = Process()
        terminalProcess.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        terminalProcess.arguments = [
            "-a",
            "Terminal",
            shellURL.path
        ]

        try terminalProcess.run()

        print("Opened Terminal window for MLX job.")

        print("Started MLX job rank \(launch.node.rank)")

        self.process = nil
        self.runningJobID = nil
    }

    func stop(jobID: String? = nil) {
        guard let proc = process else { return }

        print("Stopping MLX job:", jobID ?? runningJobID ?? "unknown")
        proc.terminate()

        proc.terminationHandler = { [weak self] proc in
            print("\nMLX job finished with code:", proc.terminationStatus)
            self?.process = nil
            self?.runningJobID = nil
        }
    }

    private func writeHostfile(
        peers: [PeerInfo],
        basePort: Int
    ) throws -> String {

        var hostEntries: [[String]] = Array(
            repeating: [],
            count: peers.count
        )

        for peer in peers {

            guard let ip = selectBestIP(from: peer.ipAddresses)
            else {
                throw jobError("Peer \(peer.nodeID) missing usable IP")
            }
            let port = basePort + peer.rank

            if ip.contains(":") {  // IPv6
                hostEntries[peer.rank] = ["[\(ip)]:\(port)"]
            } else {
                hostEntries[peer.rank] = ["\(ip):\(port)"]
            }

        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlx_hostfile.json")

        let data = try JSONSerialization.data(
            withJSONObject: hostEntries,
            options: [.prettyPrinted]
        )

        try data.write(to: tempURL)

        print("Wrote hostfile:")
        print(String(data: data, encoding: .utf8)!)

        return tempURL.path
    }

    private func jobError(_ message: String) -> NSError {
        NSError(domain: "MLXJobRunner",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: message])
    }
    
//    private func selectBestIP(from ips: [String]) -> String? {
//
//        if let tbIPv4 = ips.first(where: { $0.hasPrefix("169.254.") }) {
//             return tbIPv4
//         }
//        
//        return nil
//    }
    
    // DELETE IF NO WORK UNCOMMENT BLOCK ABOVE
    private func selectBestIP(from ips: [String]) -> String? {

        // Prefer Thunderbolt link-local IPv4 when present.
        if let tbIPv4 = ips.first(where: { $0.hasPrefix("169.254.") }) {
            return tbIPv4
        }

        // Fallback to the first IPv4 address.
        if let ipv4 = ips.first(where: { !$0.contains(":") }) {
            return ipv4
        }

        // Last resort: any address.
        return ips.first
    }
    // DELETE IF NO WORK

}
