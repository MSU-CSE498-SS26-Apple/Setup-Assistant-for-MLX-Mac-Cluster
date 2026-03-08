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
    
    // MARK: - Configure Interface
    
    func configureInterface(
        interface: String,
        subnetIndex: Int,
        isFirstInPair: Bool
    ) async throws {
        
        let base = "192.168.\(subnetIndex)"
        let ip = isFirstInPair ? "\(base).1" : "\(base).2"
        let peer = isFirstInPair ? "\(base).2" : "\(base).1"
        
        // Mirrors exactly what mlx.distributed_config does:
        // 1. Bring bridge0 down (frees en1/en2 from bridge so we can assign IPs)
        // 2. Assign IP directly to the TB interface
        // 3. Use "route change" to update the peer host route
        let script = """
        /sbin/ifconfig bridge0 down 2>/dev/null || true
        /sbin/ifconfig \(interface) inet \(ip) netmask 255.255.255.252
        /sbin/route change \(peer) -interface \(interface) 2>/dev/null || true
        """
        
        try await runAdminScript(script)

        try await waitForIP(interface: interface, ip: ip)

        print("[TBPreflight] Configured \(interface): \(ip)/30, route to \(peer) via \(interface)")
    }
    
    // MARK: - Admin Runner
    
    private func runAdminScript(_ shell: String) async throws {
        
        await Task.yield()

        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let appleScript = """
        do shell script "\(escaped)" with administrator privileges
        """

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in

            DispatchQueue.main.async {

                var error: NSDictionary?

                if let script = NSAppleScript(source: appleScript) {
                    script.executeAndReturnError(&error)
                }

                if let error = error {
                    continuation.resume(throwing: NSError(
                        domain: "ThunderboltPreflight",
                        code: 1,
                        userInfo: error as? [String: Any]
                    ))
                } else {
                    continuation.resume()
                }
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
