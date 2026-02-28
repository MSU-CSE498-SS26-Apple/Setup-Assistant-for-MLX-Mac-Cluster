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

    private let subnetBase = "10.200.0."
    private let netmask = "255.255.255.0"

    func prepareDeterministicThunderbolt(rank: Int) async {
        do {
            try await disableBridge()
            try await configureInterface(rank: rank)
        } catch {
            print("[TBPreflight] Failed:", error)
        }
    }

    // MARK: - Disable Bridge

    private func disableBridge() async throws {
        print("[TBPreflight] Removing Thunderbolt Bridge")

        let script = """
        networksetup -removenetworkservice "Thunderbolt Bridge" 2>/dev/null || true
        ifconfig bridge0 destroy 2>/dev/null || true
        """

        try await runAdminScript(script)
    }

    // MARK: - Configure Interface

    private func configureInterface(rank: Int) async throws {
        let ports = try ThunderboltDiscovery.discoverLocalPorts()

        guard let connected = ports.first(where: { $0.connectedToUUID != nil }) else {
            print("[TBPreflight] No connected TB port")
            return
        }

        let iface = connected.interface
        let ip = subnetBase + String(rank + 1)

        print("[TBPreflight] Assigning \(ip) to \(iface)")

        let script = """
        /sbin/ifconfig \(iface) inet \(ip) netmask \(netmask) up
        """

        try await runAdminScript(script)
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
