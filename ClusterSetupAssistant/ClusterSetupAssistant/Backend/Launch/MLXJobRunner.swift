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
    
    private let pythonEnvironment: PythonEnvironment
    
    init(pythonEnvironment: PythonEnvironment) {
        self.pythonEnvironment = pythonEnvironment
    }
    
    func start(launch: MLXLaunchMessage, profile: MemoryProfile) throws {
        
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
        
        /// Recreate bundled assets inside temporary job folder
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
        
        let scriptURL = jobFolder.appendingPathComponent(launch.job.scriptRelativePath)
        
        print("Launching MLX job:")
        print("  Job ID:", launch.job.jobID)
        print("  Rank:", launch.node.rank)
        print("  World Size:", launch.cluster.worldSize)
        print("Launching MLX job in Terminal...")
        
        guard let pythonInterpreter = pythonEnvironment.selectedInterpreter else {
            throw jobError("Couldn't find Python interpreter")
        }
        
        var envExports: [String] = []

        /// Apply memory settings before launching the job
        let totalMem = ClusterState.shared.totalMemory
        envExports.append(contentsOf: profile.getEnvironmentVariables(totalMemoryGB: totalMem))
        
        /// Multi-device jobs need hostfile so each rank can find its ring peer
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
        
        echo " MLX Job Starting with Profile: \(profile.rawValue)"
        echo " Rank: \(launch.node.rank)"
        echo " World Size: \(launch.cluster.worldSize)"
        sleep $(( \(launch.node.rank) * 1 ))
        
        # Wait for this rank's own Thunderbolt interface to be ready
        if [ -n "$MLX_HOSTFILE" ]; then
        MY_IP=$(python3 -c "
        import json, os
        with open('$MLX_HOSTFILE') as f:
            h = json.load(f)
        rank = int(os.environ.get('MLX_RANK','0'))
        print(h[rank][0].split(':')[0])
        ")
        echo "Waiting for interface with IP $MY_IP to be ready..."
        for i in $(seq 1 10); do
            if ifconfig | grep -q "$MY_IP"; then
                echo "Interface ready with $MY_IP"
                break
            fi
            echo "  attempt $i/10 — not ready yet, waiting 0.5s..."
            sleep 0.5
        done
        fi
        
        "\(pythonInterpreter.resolvedExecutablePath)" -u "\(scriptURL.path)" \(scriptArgs)
        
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
        
        /// Open generated script in terminal so users can see live job output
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
            
            /// Each rank connects through the previous peer in the ring
            let prev = rankedPeers[(i + n - 1) % n]
            let fwd = "\(prev.nodeID)-\(current.nodeID)"
            let rev = "\(current.nodeID)-\(prev.nodeID)"

            /// Check both UUID edge directions because the same link may be stored either way
            guard let ip =
                    graph.ipAssignments?[current.nodeID]?[fwd]?.ip ??
                    graph.ipAssignments?[current.nodeID]?[rev]?.ip
            else {
                throw jobError("Missing IP assignment for edge \(prev.hostname) -> \(current.hostname)")
            }
            
            let port = basePort + i
            hostEntries.append(["\(ip):\(port)"])
            print("[Hostfile] rank \(i) \(current.hostname) -> \(ip):\(port) (edge from \(prev.hostname))")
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
