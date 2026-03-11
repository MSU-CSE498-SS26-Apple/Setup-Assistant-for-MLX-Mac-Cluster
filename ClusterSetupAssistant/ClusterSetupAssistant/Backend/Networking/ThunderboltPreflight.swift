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
    nonisolated func configureInterface(interface: String, ip: String, peerIP: String) async throws {
        try await Task.sleep(nanoseconds: 500_000_000) // 0.5s buffer
        let script = """
        /sbin/ifconfig bridge0 down 2>/dev/null || true
        /sbin/ifconfig \(interface) inet \(ip) netmask 255.255.255.252
        /sbin/route add -host \(peerIP) -interface \(interface) 2>/dev/null || /sbin/route change -host \(peerIP) -interface \(interface) 2>/dev/null || true
        """
        try await runAdminScript(script)
        print("[TBPreflight] Configured \(interface): \(ip)/30, route to \(peerIP) via \(interface)")
    }
//    nonisolated func configureInterface(
//        interface: String,
//        ip: String,
//        peerIP: String
//    ) async throws {
//        let script = """
//        /sbin/ifconfig bridge0 down 2>/dev/null || true
//        /sbin/ifconfig \(interface) inet \(ip) netmask 255.255.255.252
//        /sbin/route change \(peerIP) -interface \(interface) 2>/dev/null || true
//        """
//        try await runAdminScript(script)
//        print("[TBPreflight] Configured \(interface): \(ip)/30, route to \(peerIP) via \(interface)")
//    }
    
    // admin runner
    nonisolated func runAdminScript(_ shell: String) async throws {
        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]
        try process.run()

        let deadline = Date().addingTimeInterval(30)
        while process.isRunning && Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        if process.isRunning {
            process.terminate()
            print("[TBPreflight] runAdminScript timed out — terminated")
        }
    }
//    nonisolated func runAdminScript(_ shell: String) async throws {
//        let escaped = shell
//            .replacingOccurrences(of: "\\", with: "\\\\")
//            .replacingOccurrences(of: "\"", with: "\\\"")
//
//        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
//
//        let process = Process()
//        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
//        process.arguments = ["-e", appleScript]
//
//        try process.run()
//        process.waitUntilExit()
//    }
}
