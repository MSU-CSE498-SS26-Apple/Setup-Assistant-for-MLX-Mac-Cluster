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

        print("Launching MLX job:")
        print("  Rank:", launch.node.rank)
        print("  World Size:", launch.cluster.worldSize)
        print("  Master Addr:", launch.cluster.masterAddr)
        print("  Master Port:", launch.cluster.masterPort)

        // Configure process
        let p = Process()
        p.executableURL = pythonExec
        p.arguments = ["-u", scriptURL.path] + launch.job.arguments

        var env = ProcessInfo.processInfo.environment

        // Python runtime
        env["PYTHONHOME"] = pythonRoot.path
        env["PYTHONPATH"] = pythonRoot
            .appendingPathComponent("lib/python3.12/site-packages")
            .path

        // Minimal MLX distributed configuration
        env["MLX_MASTER_ADDR"] = launch.cluster.masterAddr
        env["MLX_MASTER_PORT"] = "\(launch.cluster.masterPort)"
        env["MLX_WORLD_SIZE"] = "\(launch.cluster.worldSize)"
        env["MLX_RANK"] = "\(launch.node.rank)"
        env["MLX_RING_VERBOSE"] = "1"
        
        // build MLX host list from peers
        let hosts: [[String]] = launch.peers.compactMap { peer in
            guard let firstIP = peer.ipAddresses.first else { return nil }
            return ["\(firstIP):\(launch.cluster.masterPort)"]
        }

        // build JSON config
        let configDict: [String: Any] = ["hosts": hosts]

        let configData = try JSONSerialization.data(withJSONObject: configDict)

        env["MLX_DISTRIBUTED_CONFIG"] =
            String(data: configData, encoding: .utf8)

        if let iface = interfaceName(for: launch.cluster.masterAddr) {
            print("Using interface:", iface)
            env["GLOO_SOCKET_IFNAME"] = iface
            env["MLX_SOCKET_IFNAME"] = iface
        } else {
            print("Warning: Could not determine interface for master address")
        }

        p.environment = env
        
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

        print("Started MLX job \(launch.job.jobID) rank \(launch.node.rank)")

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
    
    private func interfaceName(for ipAddress: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr = ifaddr

        while let interface = ptr?.pointee {
            ptr = interface.ifa_next

            guard interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(
                interface.ifa_addr,
                socklen_t(interface.ifa_addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )

            let currentIP = String(cString: hostname)
            if currentIP == ipAddress {
                return String(cString: interface.ifa_name)
            }
        }

        return nil
    }

}
