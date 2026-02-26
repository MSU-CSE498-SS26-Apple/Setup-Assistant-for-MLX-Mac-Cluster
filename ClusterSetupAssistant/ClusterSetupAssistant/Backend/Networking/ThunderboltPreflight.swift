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

    static func run() {
        guard !hasRunAtLaunch else { return }
        hasRunAtLaunch = true
        Thread.sleep(forTimeInterval: 1.0)
        runIfNeeded()
    }

    static func runIfNeeded() {

        guard Date().timeIntervalSince(lastRunTime) > 3.0 else { return }
        lastRunTime = Date()

        print("[TBPreflight] Checking Thunderbolt health")
        do {
            let ports = try ThunderboltDiscovery.discoverLocalPorts()
            print("[TBPreflight] Found \(ports.count) port(s)")
            for port in ports {
                let hasIP = hasLinkLocalIP(interface: port.interface)
                print("[TBPreflight] \(port.interface) connected=\(port.connectedToUUID != nil) hasLinkLocal=\(hasIP)")
                guard port.connectedToUUID != nil else { continue }
                if !hasIP {
                    print("[TBPreflight] Repairing \(port.interface)")
                    bounce(interface: port.interface)
                    Thread.sleep(forTimeInterval: 2.0)
                    DispatchQueue.main.async {
                        DiscoveryService.shared?.discoveryMonitor?.portStateChanged()
                    }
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

        let semaphore = DispatchSemaphore(value: 0)

        DispatchQueue.main.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", appleScript]
            try? process.run()
            process.waitUntilExit()
            semaphore.signal()
        }

        semaphore.wait()
    }
}
