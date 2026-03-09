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

        guard let scriptData = Data(base64Encoded: launch.job.scriptBase64),
              let _ = String(data: scriptData, encoding: .utf8)
        else {
            throw jobError("Invalid scriptBase64")
        }

        let jobFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlx_job_\(launch.job.jobID)")

        try FileManager.default.createDirectory(
            at: jobFolder,
            withIntermediateDirectories: true
        )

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

        let scriptURL = jobFolder.appendingPathComponent(launch.job.scriptName)

        print("Launching MLX job:")
        print("  Job ID:", launch.job.jobID)
        print("  Rank:", launch.node.rank)
        print("  World Size:", launch.cluster.worldSize)
        print("Launching MLX job in Terminal...")

        let pythonExec = try RuntimeManager.shared.pythonExecutableURL()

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

            // Force MLX to use Thunderbolt networking instead of WiFi
            envExports.append("export GLOO_SOCKET_IFNAME=en1")
            envExports.append("export MLX_SOCKET_IFNAME=en1")
        }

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
        sleep $(( \(launch.node.rank) * 1 ))

        # Wait for Thunderbolt interface IP to be available before binding
        if [ -n "$MLX_HOSTFILE" ]; then
            MY_IP=$(python3 -c "
        import json, os
        with open('$MLX_HOSTFILE') as f:
            h = json.load(f)
        rank = int(os.environ.get('MLX_RANK', '0'))
        print(h[rank][0].split(':')[0]) if rank < len(h) else print('')
        " 2>/dev/null || echo "")
            if [ -n "$MY_IP" ]; then
                echo "Waiting for interface with IP $MY_IP to be ready..."
                for i in $(seq 1 20); do
                    if ifconfig | grep -q "$MY_IP"; then
                        echo "Interface ready with $MY_IP"
                        break
                    fi
                    echo "  attempt $i/20 — not ready yet, waiting 1s..."
                    sleep 1
                done
            fi
        fi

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

        let terminalProcess = Process()
        terminalProcess.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        terminalProcess.arguments = ["-a", "Terminal", shellURL.path]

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
        

        guard let graph = GraphState.shared.graph else {
            throw jobError("Graph unavailable for hostfile generation")
        }

        let ringNodes = graph.nodes.sorted { $0.hostUUID < $1.hostUUID }
        var hostEntries: [[String]] = []

        for (rank, node) in ringNodes.enumerated() {

            let next = ringNodes[(rank + 1) % ringNodes.count]

            let edgeKey = "\(node.hostUUID)-\(next.hostUUID)"
            let reverseKey = "\(next.hostUUID)-\(node.hostUUID)"

            guard let ip =
                graph.ipAssignments?[node.hostUUID]?[edgeKey]?.ip ??
                graph.ipAssignments?[node.hostUUID]?[reverseKey]?.ip
            else {
                throw jobError("Missing IP for ring edge \(node.hostUUID) -> \(next.hostUUID)")
            }

            hostEntries.append(["\(ip):\(basePort)"])

            print("[Hostfile] rank \(rank) -> \(ip)")
        }
        
        print("[Hostfile] ipAssignments keys:", graph.ipAssignments?.mapValues { $0.keys.sorted() } ?? [:])
        print("[Hostfile] ring order:", ringNodes.map { $0.hostUUID })
        
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlx_hostfile_\(UUID().uuidString).json")

        let data = try JSONSerialization.data(
            withJSONObject: hostEntries,
            options: [.prettyPrinted]
        )

        try data.write(to: tempURL)

        print("Wrote deterministic ring hostfile:")
        print(String(data: data, encoding: .utf8)!)

        return tempURL.path
    }

    private func jobError(_ message: String) -> NSError {
        NSError(domain: "MLXJobRunner", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
