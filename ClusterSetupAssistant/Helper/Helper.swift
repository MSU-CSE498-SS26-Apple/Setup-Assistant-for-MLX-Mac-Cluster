//
//  Helper.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 3/29/26.
//

import Foundation

// sudo launchctl remove edu.msu.cse.capstone.ClusterSetupAssistant.Helper
class Helper: NSObject, HelperProtocol {
    @objc func runCommand(cmd: String, with reply: @escaping (String) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", cmd]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let output = String(data: data, encoding: .utf8) ?? "No output"

            if process.terminationStatus != 0 {
                reply("\(process.terminationStatus):\n\(output)")
            } else {
                reply(output.trimmingCharacters(in: .whitespacesAndNewlines))
            }

        } catch {
            reply("Error running command: \(error.localizedDescription)")
        }
    }
}
