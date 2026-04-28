import Foundation

struct Host_ {
    var rank: Int
    var ssh_hostname: String
    var ports: [String]
}

struct HostfileEntry: Codable {
    let ssh: String
    let ips: [String]
    let rdma: [String]
}

enum IPConfigError: Error, LocalizedError {
    case ranOutOfIPs
    
    var errorDescription: String? {
        switch self {
        case .ranOutOfIPs:
            return "ran out of available local IPs"
        }
    }
}

func configure_ring(hosts: [Host_], ips: [String: [InterfaceIP]], ring: ([Int], Int)) {
    let (ring_list, count) = ring
    var hostfile: [HostfileEntry] = []

    for (idx, node) in ring_list.enumerated() {
        let h = hosts[node]

        /// Use previous node in the ring as this host's peer.
        let peer = ring_list[(idx - 1 + ring_list.count) % ring_list.count]

        let key = "\(node)->\(peer)"

        let ipList: [String] =
            (ips[key] ?? [])
                .prefix(count)
                .map { $0.ip }

        hostfile.append(
            HostfileEntry(
                ssh: h.ssh_hostname,
                ips: ipList,
                rdma: []
            )
        )
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

    do {
        let data = try encoder.encode(hostfile)
        if let json = String(data: data, encoding: .utf8) {
            print(json)
        } else {
            print("Failed to convert JSON data to UTF-8 string")
        }
    } catch {
        print("JSON encoding failed:", error)
    }
}

func checkValidMesh(connectivity: [[Int]]) -> Bool {
    let numNodes = connectivity.count
    
    /// Valid mesh needs a connection between every pair of nodes.
    for i in 0..<numNodes {
        for j in 0..<numNodes where i != j {
            if connectivity[i][j] <= 0 {
                return false
            }
        }
    }
    
    return true
}

func configure_jaccl(hosts: [Host_], ips: [String: [InterfaceIP]]) {
    var hostfile: [HostfileEntry] = []

    for (i, h) in hosts.enumerated() {
        var rdma: [String?] = []

        for j in 0..<hosts.count {
            if i == j {
                rdma.append(nil)
            } else {
                let key = "\(i)->\(j)"
                if let ip = ips[key]?.first?.ip {
                    rdma.append("rdma_\(ip)")
                } else {
                    rdma.append(nil)
                }
            }
        }

        hostfile.append(
            HostfileEntry(
                ssh: h.ssh_hostname,
                ips: [],
                rdma: []
            )
        )
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

    do {
        let data = try encoder.encode(hostfile)
        if let json = String(data: data, encoding: .utf8) {
            print(json)
        } else {
            print("Failed to convert JSON data to UTF-8 string")
        }
    } catch {
        print("JSON encoding failed:", error)
    }
}

func computeIPAssignments(tbHosts: [TBHost], uuidReverseIndex: ReverseIndex) throws -> [String: [String: InterfaceIP]] {
    var assigned = Set<String>()
    // hostUUID -> [edgeIndex -> InterfaceIP]
    var ips: [String: [String: InterfaceIP]] = [:]
    var ip0 = 0
    var ip1 = 0
    var edgeIndex = 0

    func token(_ h: Int, _ p: Int) -> String { "\(h):\(p)" }

    for (srcNode, host) in tbHosts.enumerated() {
        for (srcPort, port) in host.ports.enumerated() {
            guard let peerUUID = port.connectedToUUID else { continue }
            guard let (dstNode, dstPort) = uuidReverseIndex[peerUUID] else { continue }

            /// Skip reverse side of an already assigned TB link.
            if assigned.contains(token(srcNode, srcPort)) { continue }

            let ipSrc = "192.168.\(ip0).\(ip1 + 1)"
            let ipDst = "192.168.\(ip0).\(ip1 + 2)"
            let ifaceSrc = port.interface
            let ifaceDst = tbHosts[dstNode].ports[dstPort].interface

            let srcHostUUID = host.hostUUID
            let dstHostUUID = tbHosts[dstNode].hostUUID

            /// Key by hostUUID -> edgeIndex so ClusterLeader can look up by UUID.
            ips[srcHostUUID, default: [:]]["\(srcHostUUID)-\(dstHostUUID)"] = InterfaceIP(interface: ifaceSrc, ip: ipSrc)
            ips[dstHostUUID, default: [:]]["\(srcHostUUID)-\(dstHostUUID)"] = InterfaceIP(interface: ifaceDst, ip: ipDst)
            assigned.insert(token(srcNode, srcPort))
            assigned.insert(token(dstNode, dstPort))
            
            /// Leave room for a small pair on each link.
            ip1 += 4
            if ip1 > 255 {
                ip0 += 1
                ip1 = 0
            }
            if ip0 > 255 {
                throw IPConfigError.ranOutOfIPs
            }
        }
    }

    return ips
}

func extract_interface() -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
    process.arguments = ["-listallhardwareports"]

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe

    try? process.run()

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return String(data: data, encoding: .utf8)!
}
