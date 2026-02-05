import Foundation

struct Port {
    var iface: String
    var uuid: String
    var connected_to: String?
}
struct Host {
    var rank: Int
    var ssh_hostname: String
    var ports: [Port]
}

struct ThunderboltPort {
    var iface: String
    var uuid: String
    var connected_to: String?
}

struct ThunderboltHost {
    var name: String
    var ports: [ThunderboltPort]
}

struct NodePair: Hashable {
    let src: Int
    let dst: Int
}

struct NodePort: Hashable {
    let node: Int
    let port: Int
}

struct IPConfigurator {
    var ips: [NodePair: [(String, String)]] = [:]
    var hosts: [Host]
    var tb_hosts: [ThunderboltHost]

    init(hosts: [Host], tb_hosts: [ThunderboltHost], uuid_reverse_index: [String: (Int, Int)]) {
        var assigned: Set<NodePort> = []
        var ips: [NodePair: [(String, String)]] = [:]
        var ip0: Int = 0
        var ip1: Int = 0

        for (src_node, h) in tb_hosts.enumerated() {
            for (src_port, p) in h.ports.enumerated() {
                if p.connected_to == nil {
                    continue
                }
                guard uuid_reverse_index[p.connected_to!] != nil else {
                    continue
                }
                if assigned.contains(NodePort(node: src_node, port: src_port)) {
                    continue
                }

                let (dst_node, dst_port) = uuid_reverse_index[p.connected_to!]!

                let ip_src: String = "192.168.\(ip0).\(ip1 + 1)"
                let ip_dst: String = "192.168.\(ip0).\(ip1 + 2)"
                let iface_src: String = p.iface
                let iface_dst: String = tb_hosts[dst_node].ports[dst_port].iface

                ips[NodePair(src: src_node, dst: dst_node), default: []].append((iface_src, ip_src))
                ips[NodePair(src: dst_node, dst: src_node), default: []].append((iface_dst, ip_dst))

                assigned.insert(NodePort(node: src_node, port: src_port))
                assigned.insert(NodePort(node: dst_node, port: dst_port))

                ip1 += 4
                if ip1 > 255 {
                    ip0 += 1
                    ip1 = 0
                }
                if ip0 > 255 {
                    continue
                }
            }
        }

        self.ips = ips
        self.hosts = hosts
        self.tb_hosts = tb_hosts
    }
}

struct HostfileEntry: Codable {
    let ssh: String
    let ips: [String]
    let rdma: [String]
}

func configure_ring(hosts: [Host], ips: IPConfigurator, ring: ([Int], Int)) {
    let (ring_list, count) = ring
    var hostfile: [HostfileEntry] = []

    for (idx, node) in ring_list.enumerated() {
        let h = hosts[node]
        
        let peer = ring_list[(idx - 1 + ring_list.count) % ring_list.count]

        let ipList: [String] =
            (ips.ips[NodePair(src: node, dst: peer)] ?? [])
                .prefix(count)
                .map { $0.1 }

        hostfile.append(
            HostfileEntry(
                ssh: h.ssh_hostname,
                ips: ipList,
                rdma: []
            )
        )
    }

    // Major change, setup doesnt happen here.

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

// // Demo

// // Input constance and marco

// let p0_th: ThunderboltPort = ThunderboltPort(iface: "eth0", uuid: "p0", connected_to: "p1")
// let p1_th: ThunderboltPort = ThunderboltPort(iface: "eth1", uuid: "p1", connected_to: "p0")



// let p0: Port = Port(iface: "eth0", uuid: "p0", connected_to: "p1")
// let p1: Port = Port(iface: "eth1", uuid: "p1", connected_to: "p0")


// let tb_hosts: [ThunderboltHost] = [ThunderboltHost(name: "hi", ports: [p0_th]), ThunderboltHost(name: "bye",ports: [p1_th])]

// let uuid_reverse_index: [String: (Int, Int)] = ["p0": (0, 0), "p1": (1, 0)]

// let hosts: [Host] = [
//     Host(rank: 0, ssh_hostname: "host0", ports: [p0]),
//     Host(rank: 1, ssh_hostname: "host1", ports: [p1])
// ]

// // Setup

// let ipconf: IPConfigurator = IPConfigurator(hosts: hosts, tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)

// // So "output would be"
// // var ips: [NodePair: [(String, String)]] = [:]
// // var hosts: [String]
// // var tb_hosts: [Host]


// configure_ring(hosts: hosts, ips: ipconf, ring: (([0, 1], 2)))