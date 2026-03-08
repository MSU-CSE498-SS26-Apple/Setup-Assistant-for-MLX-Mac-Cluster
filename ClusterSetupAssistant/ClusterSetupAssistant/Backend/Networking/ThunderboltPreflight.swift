//
//  ThunderboltPreflight.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/26/26.
//

import Foundation

actor ThunderboltPreflight {
    
    static let shared = ThunderboltPreflight()
    private init() {}
    
    // config interface
    func configureInterface(
        interface: String,
        ip: String,
        peerIP: String
    ) async throws {
        let script = """
        /sbin/ifconfig bridge0 down 2>/dev/null || true
        /sbin/ifconfig \(interface) inet \(ip) netmask 255.255.255.252
        /sbin/route change \(peerIP) -interface \(interface) 2>/dev/null || true
        """
        try await runAdminScript(script)
        try await waitForIP(interface: interface, ip: ip)
        print("[TBPreflight] Configured \(interface): \(ip)/30, route to \(peerIP) via \(interface)")
    }
    
    // admin runner
    private func runAdminScript(_ shell: String) async throws {

        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let appleScript = """
        do shell script "\(escaped)"
        """

        try await MainActor.run {

            var error: NSDictionary?

            if let script = NSAppleScript(source: appleScript) {
                script.executeAndReturnError(&error)
            }

            if let error = error {
                print("Admin command failed:", error)
                throw NSError(
                    domain: "ThunderboltPreflight",
                    code: 1,
                    userInfo: error as? [String: Any]
                )
            }
        }
    }
    
    private func waitForIP(interface: String, ip: String) async throws {

        for _ in 0..<20 { 

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/sbin/ifconfig")
            process.arguments = [interface]

            let pipe = Pipe()
            process.standardOutput = pipe

            try process.run()
            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(decoding: data, as: UTF8.self)

            if output.contains(ip) {
                return
            }

            try await Task.sleep(nanoseconds: 100_000_000) // 100ms
        }

        throw NSError(domain: "ThunderboltPreflight", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "Interface did not acquire IP"])
    }
}
