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

    private var hasRunAtLaunch = false
    private var lastRunTime: Date = .distantPast
    private var isRepairing = false

    func run() async {
        guard !hasRunAtLaunch else { return }
        hasRunAtLaunch = true
        try? await Task.sleep(for: .seconds(1))
        await runIfNeeded()
    }

    func runIfNeeded() async {
        guard !isRepairing else {
            print("[TBPreflight] Repair already in progress — skipping")
            return
        }

        guard Date().timeIntervalSince(lastRunTime) > 5.0 else { return }
        lastRunTime = Date()

        do {
            let ports = try ThunderboltDiscovery.discoverLocalPorts()
            guard let connectedPort = ports.first(where: { $0.connectedToUUID != nil }) else {
                return
            }

            let hasIP = hasLinkLocalIP(interface: connectedPort.interface)

            if hasIP {
                print("[TBPreflight] Connected port has IP — no repair needed")
                return
            }

            print("[TBPreflight] Missing IP on \(connectedPort.interface). Waiting before repair...")
            try? await Task.sleep(for: .seconds(2))

            // Re-check after wait
            let refreshedPorts = try ThunderboltDiscovery.discoverLocalPorts()
            guard let refreshedPort = refreshedPorts.first(where: {
                $0.interface == connectedPort.interface &&
                $0.connectedToUUID != nil
            }) else {
                print("[TBPreflight] Port disappeared after wait — skipping repair")
                return
            }

            guard !hasLinkLocalIP(interface: refreshedPort.interface) else {
                print("[TBPreflight] IP auto-assigned — repair not needed")
                return
            }

            isRepairing = true
            print("[TBPreflight] Repairing \(refreshedPort.interface)")

            // Detach so osascript's admin prompt doesn't block the actor
            let iface = refreshedPort.interface
            await Task.detached {
                Self.bounce(interface: iface)
            }.value

            try? await Task.sleep(for: .seconds(3))
            isRepairing = false

        } catch {
            print("[TBPreflight] Discovery failed:", error)
        }
    }

    private nonisolated func hasLinkLocalIP(interface: String) -> Bool {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return false }
        defer { freeifaddrs(ifaddr) }

        var ptr = ifaddr
        while let interfaceData = ptr?.pointee {
            defer { ptr = interfaceData.ifa_next }
            let name = String(cString: interfaceData.ifa_name)
            guard name == interface else { continue }
            guard interfaceData.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interfaceData.ifa_addr,
                        socklen_t(interfaceData.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count),
                        nil, 0, NI_NUMERICHOST)

            let ip = String(cString: hostname)
            if ip.hasPrefix("169.254.") { return true }
        }
        return false
    }

    private static func bounce(interface: String) {
        let script = "/sbin/ifconfig \(interface) down && /sbin/ifconfig \(interface) up"
        runAdminScript(script)
    }

    private static func runAdminScript(_ shell: String) {
        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            print("[TBPreflight] osascript failed:", error)
        }
    }
}
