struct Port {
    var iface: String
    var uuid: String
    var connected_to: String?
}
struct Host {
    var ports: [Port]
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
    var hosts: [String]
    var tb_hosts: [Host]

    init(hosts: [String], tb_hosts: [Host], uuid_reverse_index: [String: (Int, Int)]) {
        var assigned: Set<NodePort> = []
        var ips: [NodePair: [(String, String)]] = [:]
        var ip0: Int = 09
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



// Demo

// Input constance and marco

// let p0: Port = Port(iface: "eth0", uuid: "p0", connected_to: "p1")
// let p1: Port = Port(iface: "eth1", uuid: "p1", connected_to: "p0")

// let tb_hosts: [Host] = [Host(ports: [p0]), Host(ports: [p1])]

// let uuid_reverse_index: [String: (Int, Int)] = ["p0": (0, 0), "p1": (1, 0)]

// let hosts: [String] = ["host0", "host1"]


// Setup

// let ipconf: IPConfigurator = IPConfigurator(hosts: hosts, tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)

// So "output would be"
// var ips: [NodePair: [(String, String)]] = [:]
// var hosts: [String]
// var tb_hosts: [Host]
