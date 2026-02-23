import Foundation

struct ThunderboltReceptacle: Codable {
    let receptacle_id_key: String
}

struct ThunderboltDevice: Codable {
    let domain_uuid_key: String!
    let device_name_key: String
    let receptacle_1_tag: ThunderboltReceptacle
    let _items: [ConnectedItem]?
}

struct ConnectedItem: Codable {
    let domain_uuid_key: String
}

struct ThunderboltRoot: Codable {
    let SPThunderboltDataType: [ThunderboltDevice]
}

func extract_tb_data() -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
    process.arguments = ["SPThunderboltDataType", "-json"]

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe

    try? process.run()

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return String(data: data, encoding: .utf8)!
}

func parse_hardware_ports(ports_string: String) -> [String: String] {
    var ports: [String: String] = [:]
    var port_name: String? = nil

    for l in ports_string.split(separator: "\n") {
        let stripped = l.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if stripped.hasPrefix("Hardware Port:") {
            port_name = String(stripped[stripped.index(stripped.startIndex, offsetBy: 15)...])
        } else if stripped.hasPrefix("Device:"), let name = port_name {
            ports[name] = String(stripped[stripped.index(stripped.startIndex, offsetBy: 8)...])
            port_name = nil
        }
    }

    return ports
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

func extract_connectivity(thunderbolt_connections: [ThunderboltRoot], interface_maps: [[String : String]]) -> ([TBHost], [String: (Int, Int)]) {
    var tb_hosts: [TBHost] = []

    for (c, iface_map) in zip(thunderbolt_connections, interface_maps) {
        var name: String = ""
        var ports: [TBPort] = []

        for t in c.SPThunderboltDataType {
            guard let uuid = t.domain_uuid_key else {
                continue
            }

            name = t.device_name_key
            let tag = t.receptacle_1_tag.receptacle_id_key

            let connectedItems = t._items?.filter { !$0.domain_uuid_key.isEmpty } ?? []
            let connectedTo = connectedItems.first?.domain_uuid_key


            guard let iface: String = iface_map["Thunderbolt \(tag)"] else {
                continue
            }


            ports.append(TBPort(interface: iface, portUUID: uuid, connectedToUUID: connectedTo))
        }
        // GOTTA DO SORT STUFF
        tb_hosts.append(TBHost(hostUUID: name, ports: ports))
    }

    var uuid_reverse_index: [String: (Int, Int)] = [:]

    for (i, h) in tb_hosts.enumerated() {
        for (j, p) in h.ports.enumerated() {
            if let connectedUUID = p.connectedToUUID {
                uuid_reverse_index[connectedUUID] = (i, j)
            }
        }
    }

    return (tb_hosts, uuid_reverse_index)
}
