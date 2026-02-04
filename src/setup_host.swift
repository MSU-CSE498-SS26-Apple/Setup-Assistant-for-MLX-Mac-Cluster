// NodePair dtype in ipconfig

func setup_host(host_idx: Int, hosts: [String], ips: [NodePair: [(String, String)]]) {
    let netmask: String = "255.255.255.252"

    // let h = hosts[host_idx]

    var command: String = ""
    command += "sudo ifconfig bridge0 down\n"

    for j in hosts.indices {
        let idx_pair: NodePair = NodePair(src: host_idx, dst: j)
        let reverse_idx_pair: NodePair = NodePair(src: j, dst: host_idx)

        if host_idx == j || ips.keys.contains(idx_pair) {
            continue
        }

        if let entries = ips[idx_pair], let reverse_entries = ips[reverse_idx_pair] {
            for ((iface, ip), (_, peer)) in zip(entries, reverse_entries) {
                command += "sudo ifconfig \(iface) inet \(ip) netmask \(netmask)\n"
                command += "sudo route change \(peer) -interface \(iface)\n"
            }
        }
    }

    // Eventually change this run command
    print(command)
}