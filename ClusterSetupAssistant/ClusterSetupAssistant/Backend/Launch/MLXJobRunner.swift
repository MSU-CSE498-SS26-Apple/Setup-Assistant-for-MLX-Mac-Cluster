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
        sleep $(( \(launch.node.rank) * 2 ))
        
        # Wait for Thunderbolt interface IP to be available before binding
        # Wait for previous rank in the ring to be reachable
        if [ -n "$MLX_HOSTFILE" ] && [ "$MLX_RANK" -gt 0 ]; then
        
        MY_IP=$(python3 -c "
        import json, os
        with open('$MLX_HOSTFILE') as f:
            h = json.load(f)
        rank = int(os.environ.get('MLX_RANK','0'))
        print(h[rank][0].split(':')[0])
        ")
        
        PREV_IP=$(python3 -c "
        import json, os
        with open('$MLX_HOSTFILE') as f:
            h = json.load(f)
        rank = int(os.environ.get('MLX_RANK','0'))
        prev = (rank - 1) % len(h)
        print(h[prev][0].split(':')[0])
        ")
        
        echo "Rank $MLX_RANK waiting for previous node $PREV_IP..."
        
        for i in $(seq 1 30); do
            if ping -c1 $PREV_IP >/dev/null 2>&1; then
                echo "Previous node reachable"
                break
            fi
            echo "  attempt $i/30..."
            sleep 1
        done
        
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
        self.process = terminalProcess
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
        
        let rankedPeers = peers.sorted { $0.rank < $1.rank }
        let n = rankedPeers.count
        var hostEntries: [[String]] = []
        
        for i in 0 ..< n {
            let current = rankedPeers[i]
            let next    = rankedPeers[(i + 1) % n]
            let fwd = "\(current.nodeID)-\(next.nodeID)"
            let rev = "\(next.nodeID)-\(current.nodeID)"
            
            guard let ip =
                    graph.ipAssignments?[current.nodeID]?[fwd]?.ip ??
                    graph.ipAssignments?[current.nodeID]?[rev]?.ip
            else {
                throw jobError("Missing IP assignment for edge \(current.hostname) -> \(next.hostname)")
            }
            
            let port = basePort + i
            hostEntries.append(["\(ip):\(port)"])
            print("[Hostfile] rank \(i) \(current.hostname) -> \(ip):\(port) (edge to \(next.hostname))")
        }
        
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
