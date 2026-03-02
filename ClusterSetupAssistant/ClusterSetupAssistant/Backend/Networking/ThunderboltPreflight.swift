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

    func prepareDeterministicThunderbolt() async {
        do {
            try await disableBridge()
        } catch {
            print("[TBPreflight] Failed:", error)
        }
    }

    // MARK: - Disable Bridge

    private func disableBridge() async throws {
        let script = """
        networksetup -setnetworkserviceenabled "Thunderbolt Bridge" off
        """
        try await runAdminScript(script)
    }

    // MARK: - Configure Interface

    func configureInterface(
        interface: String,
        subnetIndex: Int,
        isFirstInPair: Bool
    ) async throws {

        let base = "192.168.\(subnetIndex)"
        let ip = isFirstInPair ? "\(base).1" : "\(base).2"
        let peer = isFirstInPair ? "\(base).2" : "\(base).1"
        let network = "\(base).0"
        let script = """
        /sbin/ifconfig \(interface) inet \(ip) netmask 255.255.255.252 up
        /sbin/route delete -host \(peer) 2>/dev/null || true
        /sbin/route add -host \(peer) -interface \(interface)
        """
        
        try await runAdminScript(script)
        print("[TBPreflight] Configured \(interface): \(ip)/30, route to \(peer) via \(interface)")
    }

    // MARK: - Admin Runner

    private func runAdminScript(_ shell: String) async throws {
        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]

        try process.run()
        process.waitUntilExit()
    }
}
