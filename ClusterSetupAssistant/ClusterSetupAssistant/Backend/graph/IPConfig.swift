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

func computeIPAssignments(tbHosts: [TBHost], uuidReverseIndex: ReverseIndex) throws -> [String: [InterfaceIP]] {
    var assigned = Set<String>()
    var ips: [String: [InterfaceIP]] = [:]
    var ip0 = 0
    var ip1 = 0

    func token(_ h: Int, _ p: Int) -> String { "\(h):\(p)" }
    func key(_ a: Int, _ b: Int) -> String { "\(a)->\(b)" }

    for (srcNode, host) in tbHosts.enumerated() {
        for (srcPort, port) in host.ports.enumerated() {
            guard let peerUUID = port.connectedToUUID else { continue }
            guard let (dstNode, dstPort) = uuidReverseIndex[peerUUID] else { continue }
            
            if assigned.contains(token(srcNode, srcPort)) { continue }

            let ipSrc = "192.168.\(ip0).\(ip1 + 1)"
            let ipDst = "192.168.\(ip0).\(ip1 + 2)"
            let ifaceSrc = port.interface
            let ifaceDst = tbHosts[dstNode].ports[dstPort].interface

            ips[key(srcNode, dstNode), default: []].append(InterfaceIP(interface: ifaceSrc, ip: ipSrc))
            ips[key(dstNode, srcNode), default: []].append(InterfaceIP(interface: ifaceDst, ip: ipDst))

            assigned.insert(token(srcNode, srcPort))
            assigned.insert(token(dstNode, dstPort))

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
