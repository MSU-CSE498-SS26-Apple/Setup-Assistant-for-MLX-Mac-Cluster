//
//  ThunderboltPreflight.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/26/26.
//

import Foundation

enum ThunderboltPreflight {

    private static var hasRunAtLaunch = false
    private static var lastRunTime: Date = .distantPast
    private static var isRepairing = false

    static func run() {
        guard !hasRunAtLaunch else { return }
        hasRunAtLaunch = true
        Thread.sleep(forTimeInterval: 1.0)
        runIfNeeded()
    }

    static func runIfNeeded() {

        guard !isRepairing else {
            print("[TBPreflight] Repair already in progress — skipping")
            return
        }

        guard Date().timeIntervalSince(lastRunTime) > 5.0 else { return }
        lastRunTime = Date()

        do {
            let ports = try ThunderboltDiscovery.discoverLocalPorts()

            for port in ports {
                guard port.connectedToUUID != nil else { continue }

                let hasIP = hasLinkLocalIP(interface: port.interface)

                if !hasIP {
                    isRepairing = true
                    print("[TBPreflight] Repairing \(port.interface)")
                    bounce(interface: port.interface)
                    Thread.sleep(forTimeInterval: 3.0)
                    isRepairing = false
                }
            }
        } catch {
            print("[TBPreflight] Discovery failed:", error)
        }
    }

    private static func hasLinkLocalIP(interface: String) -> Bool {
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
