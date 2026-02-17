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

        let p = Process()

        let pythonExec = try RuntimeManager.shared.pythonExecutableURL()

        p.executableURL = pythonExec
        p.arguments = ["-u", scriptURL.path] + launch.job.arguments

        var env = ProcessInfo.processInfo.environment

        // Distributed Ring Backend
        if launch.cluster.worldSize > 1 {

            print("Launching in distributed ring mode")

            let basePort = 32323

            let hostfilePath = try writeHostfile(
                peers: launch.peers,
                basePort: basePort
            )

            env["MLX_RANK"] = "\(launch.node.rank)"
            env["MLX_HOSTFILE"] = hostfilePath
            env["MLX_RING_VERBOSE"] = "1"

        } else {
            print("Launching in single-node mode")
        }

        p.environment = env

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

        p.currentDirectoryURL = jobFolder

        try p.run()
        process = p

        print("Started MLX job rank \(launch.node.rank)")

        p.terminationHandler = { proc in
            print("\nMLX job finished with code:", proc.terminationStatus)
        }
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
    
    private func selectBestIP(from ips: [String]) -> String? {

        // Prefer Thunderbolt IPv6 (fe80::%enX)
        if let tbIPv6 = ips.first(where: { $0.hasPrefix("fe80::") && $0.contains("%en") }) {
            return tbIPv6
        }

        // Fallback: Thunderbolt IPv4 169.254
        if let tbIPv4 = ips.first(where: { $0.hasPrefix("169.254.") }) {
            return tbIPv4
        }

        // Fallback: Any non-loopback IPv4
        if let ipv4 = ips.first(where: { $0.contains(".") && !$0.hasPrefix("127.") }) {
            return ipv4
        }

        // Last resort: any IPv6
        if let ipv6 = ips.first(where: { $0.hasPrefix("fe80::") }) {
            return ipv6
        }

        return nil
    }

}
