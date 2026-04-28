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
    
    /// Config interface
    nonisolated func configureInterface(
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
        print("[TBPreflight] Configured \(interface): \(ip)/30, route to \(peerIP) via \(interface)")
    }
    
    /// Admin runner
    nonisolated func runAdminScript(_ shell: String) async throws {
        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        /// Run the network configuration script through an admin prompt
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]

        try process.run()
        process.waitUntilExit()
    }
}

