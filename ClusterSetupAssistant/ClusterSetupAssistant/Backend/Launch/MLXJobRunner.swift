//
//  MLXJobRunner.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/12/26.
//

import Foundation

// one job at a time
// start/stop by JobID
final class MLXJobRunner {

    private(set) var runningJobID: String?
    private var process: Process?

    func start(launch: MLXLaunchMessage) throws {
        // prevent double-start
        if process?.isRunning == true {
            throw NSError(domain: "MLXJobRunner", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Job already running"])
        }

        runningJobID = launch.job.jobID

        // run python script locally
        // can later swap this to call into MLX init/distributed
        let p = Process()

        guard let pythonPath = RuntimeManager.shared.bundledPythonPath else {
            throw NSError(domain: "MLXJobRunner", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Bundled Python missing"])
        }

        p.executableURL = URL(fileURLWithPath: pythonPath)



        // Decode script from base64
        guard let scriptData = Data(base64Encoded: launch.job.scriptBase64),
              let scriptString = String(data: scriptData, encoding: .utf8) else {
            print("Failed to decode scriptBase64")
            return
        }

        // Write to temporary file
        let tempDir = FileManager.default.temporaryDirectory
        let scriptURL = tempDir.appendingPathComponent("mlx_job_\(launch.job.jobID).py")

        do {
            try scriptString.write(to: scriptURL, atomically: true, encoding: String.Encoding.utf8)
        } catch {
            print("Failed to write script to disk:", error)
            return
        }

        // Now run python with file path
        p.arguments = [scriptURL.path] + launch.job.arguments


        var env = ProcessInfo.processInfo.environment
        // cluster vars
        env["RANK"] = "\(launch.node.rank)"
        env["WORLD_SIZE"] = "\(launch.cluster.worldSize)"
        env["MASTER_ADDR"] = launch.cluster.masterAddr
        env["MASTER_PORT"] = "\(launch.cluster.masterPort)"


        // user-provided env overrides
        for (k, v) in launch.job.environment { env[k] = v }
        p.environment = env

        // capture logs
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        
        if let out = p.standardOutput as? Pipe {
            out.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty, let str = String(data: data, encoding: .utf8) {
                    print("[JOB stdout]", str)
                }
            }
        }

        if let err = p.standardError as? Pipe {
            err.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty, let str = String(data: data, encoding: .utf8) {
                    print("[JOB stderr]", str)
                }
            }
        }

        process = p
        
        p.terminationHandler = { [weak self] _ in
            guard let self else { return }
            print("[JOB] terminated:", self.runningJobID ?? "unknown")

            self.process = nil
            self.runningJobID = nil
        }
        
        try p.run()
    }

    func stop(jobID: String) {
        guard jobID == runningJobID else { return }
        process?.terminate()
        process = nil
        runningJobID = nil
    }
}
