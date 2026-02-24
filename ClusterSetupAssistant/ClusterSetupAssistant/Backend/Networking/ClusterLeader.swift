//
//  ClusterLeader.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Network
import Foundation

final class ClusterLeader {

    private let nodeID: String
    private var connectedPeers: [(connection: NWConnection?, info: [String: Any])] = []

    var name: String = ""
    var devices: Devices

    private var readyPeers = Set<String>()

    init(nodeID: String, devices: Devices) {
        self.nodeID = nodeID
        self.devices = devices
    }


    func start() {
        print("[ClusterLeader] start() — registering self and broadcasting initial state")
        registerSelf()
        broadcastClusterState()
    }

    /// The connection handler passed to DiscoveryService.becomeLeader(onConnection:).
    /// DiscoveryService calls this on networkQueue for each new connection.
    func handleIncomingConnection(_ connection: NWConnection) {
        print("[ClusterLeader] Incoming peer connection — starting and handling")

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }

            switch state {
            case .failed(let err):
                print("[ClusterLeader] peer connection failed:", err)
                DispatchQueue.main.async { self.removePeer(for: connection) }

            case .cancelled:
                print("[ClusterLeader] peer connection cancelled")
                DispatchQueue.main.async { self.removePeer(for: connection) }
//            case .failed(let err):
//                print("[ClusterLeader] peer connection failed:", err)
//                self.removePeer(for: connection)
//
//            case .cancelled:
//                print("[ClusterLeader] peer connection cancelled")
//                self.removePeer(for: connection)

            default:
                break
            }
        }

        connection.start(queue: .main)
        handleConnection(connection)
    }
    
//    func handleIncomingConnection(_ connection: NWConnection) {
//        print("[ClusterLeader] Incoming peer connection — starting and handling")
//        connection.start(queue: .main)
//        handleConnection(connection)
//    }

    private func handleConnection(_ connection: NWConnection) {
        receiveJSON(from: connection) { json in
            guard let type = json["type"] as? String else { return }
            
            // NEW ERROR LOGGING STUFF DELETE IF IT DOESN'T WORK
            // MLX protocol messages (status/errors from peers)
            if type.hasPrefix("mlx_") {
                do {
                    let decoded = try MLXMsgDecoder().decode(from: json)
                    switch decoded {
                    case .status(let statusMessage):
                        let detail = statusMessage.message ?? ""
                        print("[ClusterLeader] MLX status from \(statusMessage.nodeID): \(statusMessage.status.rawValue) \(detail)")

                        DispatchQueue.main.async {
                            NotificationCenter.default.post(
                                name: .mlxStatusUpdate,
                                object: nil,
                                userInfo: [
                                    "jobID": statusMessage.jobID,
                                    "nodeID": statusMessage.nodeID,
                                    "status": statusMessage.status.rawValue,
                                    "message": detail
                                ]
                            )
                        }

                        if statusMessage.status == .failed {
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(
                                    name: .mlxLaunchError,
                                    object: nil,
                                    userInfo: [
                                        "jobID": statusMessage.jobID,
                                        "nodeID": statusMessage.nodeID,
                                        "message": detail
                                    ]
                                )
                            }
                        }

                    default:
                        break
                    }
                } catch {
                    print("[ClusterLeader] Failed to decode MLX message:", error)
                }
                return
            }
            // BLOCK ENDS HERE, DELETE IF DOESN'T WORK

            switch type {
            case "hello":
                guard let id = json["node_id"] as? String else { return }

                if let tbPorts = json["tb_ports"] as? [[String: Any]] {
                    print("[ClusterLeader] hello from \(id) — tb_ports: \(tbPorts.count)")
                } else {
                    print("[ClusterLeader] hello from \(id) — no tb_ports")
                }

                guard !self.connectedPeers.contains(where: {
                    $0.info["node_id"] as? String == id
                }) else {
                    print("[ClusterLeader] Duplicate peer ignored: \(id)")
                    return
                }

                var deviceInfo = json
                deviceInfo.removeValue(forKey: "type")

                self.connectedPeers.append((connection: connection, info: deviceInfo))

                sendJSON([
                    "type": "ack",
                    "cluster_size": self.connectedPeers.count
                ], over: connection)

                self.broadcastClusterState()

                if let tbConnections = json["tbConnections"] as? String,
                   let ifaceMap = json["ifaceMap"] as? String {
                    self.devices.addDevice(DeviceInfo(
                        tbConnections: tbConnections,
                        ifaceMap: ifaceMap,
                        deviceName: SystemInfo.deviceName,
                        modelName: SystemInfo.modelName,
                        hostname: SystemInfo.hostName,
                        chipName: SystemInfo.chipName,
                        unifiedMemory: SystemInfo.unifiedMemory
                    ))
                }

            case "peer_ready":
                if let id = json["node_id"] as? String {
                    print("[ClusterLeader] Peer ready: \(id)")
                    self.readyPeers.insert(id)
                }
                
            case "peer_update":
                guard let id = json["node_id"] as? String else { return }

                let tbLen = (json["tbConnections"] as? String)?.count ?? -1
                let ifaceLen = (json["ifaceMap"] as? String)?.count ?? -1
                print("[Leader] peer_update from \(id) tbLen=\(tbLen) ifaceLen=\(ifaceLen)")

                // find the peer entry for this node_id and update data
                if let idx = self.connectedPeers.firstIndex(where: { $0.info["node_id"] as? String == id }) {
                    var updated = self.connectedPeers[idx].info

                    if let tbConnections = json["tbConnections"] as? String {
                        updated["tbConnections"] = tbConnections
                    }
                    if let tbPorts = json["tb_ports"] as? [[String: Any]] {
                        updated["tb_ports"] = tbPorts
                    }
                    if let ifaceMap = json["ifaceMap"] as? String {
                        updated["ifaceMap"] = ifaceMap
                    }
                    if let ips = json["ip_addresses"] as? [String] {
                        updated["ip_addresses"] = ips
                    }

                    self.connectedPeers[idx].info = updated
                    self.broadcastClusterState()
                } else {
                    print("[Leader] peer_update for unknown id \(id) (maybe already removed)")
                }

            default:
                print("[ClusterLeader] Unknown message type: \(json)")
            }
        }
    }

    private func broadcastClusterState() {
        refreshSelfInfo()
        
        let clusterData: [String: Any] = [
            "type": "cluster_update",
            "total_peers": connectedPeers.count,
            "peers": connectedPeers.map { $0.info }
        ]

        print("[ClusterLeader] Broadcasting cluster state to \(connectedPeers.count) peer(s)")

        for (connection, _) in connectedPeers {
            guard let connection else { continue }
            sendJSON(clusterData, over: connection)
        }

        ClusterState.shared.update(from: clusterData)
    }
    
    private func removePeer(for connection: NWConnection) {
        let targetID = ObjectIdentifier(connection)

        if let idx = connectedPeers.firstIndex(where: { tuple in
            guard let c = tuple.connection else { return false }
            return ObjectIdentifier(c) == targetID
        }) {
            let removedNode = connectedPeers[idx].info["node_id"] as? String ?? "unknown"
            let removedHost = connectedPeers[idx].info["hostname"] as? String ?? "unknown"
            print("[ClusterLeader] Removing peer node_id=\(removedNode) host=\(removedHost) (connection dropped)")

            connectedPeers.remove(at: idx)
            broadcastClusterState()
        } else {
            print("[ClusterLeader] removePeer: connection not found in connectedPeers")
        }
    }

    private func refreshSelfInfo() {
        // leader is always the entry with connection == nil
        guard let idx = connectedPeers.firstIndex(where: { $0.connection == nil }) else { return }

        var updated = connectedPeers[idx].info
        updated["ip_addresses"]  = getLocalIPAddresses()
        updated["tbConnections"] = extract_tb_data()
        updated["ifaceMap"]      = extract_interface()

        connectedPeers[idx].info = updated
    }
    
    private func registerSelf() {
        let selfInfo: [String: Any] = [
            "node_id": nodeID,
            "device_name": SystemInfo.deviceName,
            "model_name": SystemInfo.modelName,
            "hostname": SystemInfo.hostName,
            "chip_name": SystemInfo.chipName,
            "unified_memory": SystemInfo.unifiedMemory,
            "operating_system": SystemInfo.operatingSystem,
            "ip_addresses": getLocalIPAddresses(),
            "tbConnections": extract_tb_data(),
            "ifaceMap": extract_interface(),
            "role": "leader",
            "is_self": true
        ]

        connectedPeers.append((connection: nil, info: selfInfo))
    }

    func getClusterStatus() -> [String: Any] {
        return [
            "total_peers": connectedPeers.count,
            "peers": connectedPeers
        ]
    }

    private func getLeaderIP() -> String {
        if connectedPeers.count == 1 { return "127.0.0.1" }
        return discoverActualIP() ?? "127.0.0.1"
    }

    private func getLocalIPAddresses() -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return [] }
        defer { freeifaddrs(ifaddr) }

        var addresses: [String] = []
        var ptr = ifaddr

        while let interface = ptr?.pointee {
            ptr = interface.ifa_next
            let name = String(cString: interface.ifa_name)
            guard name != "lo0",
                  interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
            addresses.append(String(cString: hostname))
        }

        return addresses
    }

    private func discoverActualIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr = ifaddr

        while ptr != nil {
            defer { ptr = ptr?.pointee.ifa_next }
            guard let interface = ptr?.pointee else { continue }
            guard interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: interface.ifa_name)
            guard name != "lo0" else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)

            let ip = String(cString: hostname)
            if ip.hasPrefix("169.254.") { return ip }
            if fallback == nil { fallback = ip }
        }

        return fallback
    }

    private func sendRawData(_ data: Data, over connection: NWConnection) {
        var length = UInt32(data.count).bigEndian
        let header = Data(bytes: &length, count: 4)
        connection.send(content: header + data, completion: .contentProcessed { error in
            if let error { print("[ClusterLeader] Send error:", error) }
        })
    }

    private func sendLaunchMessage(_ message: MLXLaunchMessage, over connection: NWConnection?) {
        do {
            let data = try JSONEncoder().encode(message)
            if let connection {
                sendRawData(data, over: connection)
            } else {
                print("[ClusterLeader] Leader launching locally with rank \(message.node.rank)")
                try RuntimeManager.shared.launch(message)
            }
        } catch {
            print("[ClusterLeader] Failed to launch:", error)
        }
    }

    // MARK: - Cluster Launch

    func launchCluster(scriptURL: URL) {
        do {
            try RuntimeManager.shared.ensureEnvironment()
        } catch {
//            print("[ClusterLeader] Runtime setup failed:", error)
//            return
            
            // DELETE IF NO WORK + UNCOMMENT TWO LINES ABOVE
            let msg = (error as NSError).localizedDescription
            print("[ClusterLeader] Runtime setup failed:", msg)

            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .mlxLaunchError,
                    object: nil,
                    userInfo: [
                        "jobID": "local", // no jobID yet here
                        "nodeID": "leader",
                        "message": msg
                    ]
                )
            }
            return
            // DELETE IF NO WORK
        }

        print("[ClusterLeader] Launching distributed MLX job...")

        let jobID = UUID().uuidString

        let originalScript: String
        do {
            originalScript = try String(contentsOf: scriptURL, encoding: .utf8)
        } catch {
//            print("[ClusterLeader] Failed to read script:", error)
//            return
            
            // DELETE IF NO WORK UNCOMMENT TWO LINES ABOVE
            let msg = "Failed to read script: \((error as NSError).localizedDescription)"
            print("[ClusterLeader] \(msg)")
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .mlxLaunchError,
                    object: nil,
                    userInfo: [
                        "jobID": "local",
                        "nodeID": "leader",
                        "message": msg
                    ]
                )
            }
            return
            // DELETE IF NO WORK
        }

        guard let scriptData = originalScript.data(using: .utf8) else {
//            print("[ClusterLeader] Failed to encode script")
//            return
            
            // DELETE IF NO WORK UNCOMMENT TWO LINES ABOVE
            let msg = "Failed to encode script as UTF-8"
            print("[ClusterLeader] \(msg)")
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .mlxLaunchError,
                    object: nil,
                    userInfo: [
                        "jobID": "local",
                        "nodeID": "leader",
                        "message": msg
                    ]
                )
            }
            return
            // DELETE IF NO WORK
        }

        let scriptFolder = scriptURL.deletingLastPathComponent()
        let assets: [AssetFile]
        do {
            assets = try collectAssets(from: scriptFolder)
            print("[ClusterLeader] Collected \(assets.count) asset(s)")
        } catch {
            print("[ClusterLeader] Failed collecting assets:", error)
            return
        }

        let jobConfig = JobConfig(
            jobID: jobID,
            scriptBase64: scriptData.base64EncodedString(),
            scriptName: scriptURL.lastPathComponent,
            arguments: [],
            environment: [:],
            assets: assets
        )

        let sorted = connectedPeers.sorted {
            ($0.info["node_id"] as? String ?? "") <
            ($1.info["node_id"] as? String ?? "")
        }

        var peersList: [PeerInfo] = []

        // Force leader first
        if let leader = sorted.first(where: {
            ($0.info["node_id"] as? String) == self.nodeID
        }),
           let nodeID = leader.info["node_id"] as? String,
           let hostname = leader.info["hostname"] as? String,
           let ips = leader.info["ip_addresses"] as? [String] {

            peersList.append(
                PeerInfo(
                    nodeID: nodeID,
                    hostname: hostname,
                    ipAddresses: ips,
                    rank: 0
                )
            )
        }

        let others = sorted.filter {
            ($0.info["node_id"] as? String) != self.nodeID
        }

        for (index, peer) in others.enumerated() {
            guard let nodeID = peer.info["node_id"] as? String,
                  let hostname = peer.info["hostname"] as? String,
                  let ips = peer.info["ip_addresses"] as? [String]
            else { continue }

            peersList.append(
                PeerInfo(
                    nodeID: nodeID,
                    hostname: hostname,
                    ipAddresses: ips,
                    rank: index + 1
                )
            )
        }


        let clusterConfig = ClusterConfig(
            worldSize: peersList.count,
            masterAddr: getLeaderIP(),
            masterPort: 32323
        )

        for peer in peersList {
            let launchMessage = MLXLaunchMessage(
                type: .launch,
                protocolVersion: 1,
                job: jobConfig,
                cluster: clusterConfig,
                node: NodeConfig(rank: peer.rank, nodeID: peer.nodeID, hostname: peer.hostname),
                peers: peersList
            )

            if let tuple = connectedPeers.first(where: { $0.info["node_id"] as? String == peer.nodeID }) {
                sendLaunchMessage(launchMessage, over: tuple.connection)
            }
        }

        scriptURL.stopAccessingSecurityScopedResource()
    }

    private func collectAssets(from folder: URL) throws -> [AssetFile] {
        var assets: [AssetFile] = []
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
        for case let fileURL as URL in enumerator {
            if fileURL.hasDirectoryPath { continue }
            let data = try Data(contentsOf: fileURL)
            let relative = fileURL.path.replacingOccurrences(of: folder.path + "/", with: "")
            assets.append(AssetFile(relativePath: relative, base64Data: data.base64EncodedString()))
        }
        return assets
    }

    // MARK: - IP Configuration

    func createIP() {
        var thunderbolt_connections: [ThunderboltRoot] = []
        var interface_maps: [[String: String]] = []
        var hosts: [Host_] = []

        let decoder = JSONDecoder()

        for (idx, device) in devices.devices.enumerated() {
            do {
                let root = try decoder.decode(ThunderboltRoot.self, from: Data(device.tbConnections.utf8))
                thunderbolt_connections.append(root)
            } catch {
                print("[ClusterLeader] Failed to decode TB data:", error)
                break
            }
            interface_maps.append(parse_hardware_ports(ports_string: device.ifaceMap))
            hosts.append(Host_(rank: idx, ssh_hostname: "\(idx)", ports: ["35.9.22.8\(idx)"]))
        }

        let (tb_hosts, uuid_reverse_index) = extract_connectivity(
            thunderbolt_connections: thunderbolt_connections,
            interface_maps: interface_maps
        )

        //let ips = IPConfigurator(hosts: hosts, tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)
//        var ips: [String: [InterfaceIP]] = [:]
//        do {
//            let ips = try computeIPAssignments(
//                tbHosts: tb_hosts,
//                uuidReverseIndex: uuid_reverse_index
//            )
//        } catch IPConfigError.ranOutOfIPs {
//            print("Ran out of IP addresses.")
//        } catch {
//            print("Unexpected error: \(error.localizedDescription)")
//        }
        var ips: [String: [InterfaceIP]] = [:]

        do {
            ips = try computeIPAssignments(
                tbHosts: tb_hosts,
                uuidReverseIndex: uuid_reverse_index
            )
        } catch IPConfigError.ranOutOfIPs {
            print("Ran out of IP addresses.")
        } catch {
            print("Unexpected error: \(error.localizedDescription)")
        }
        
        print("[ClusterLeader] TB hosts:", tb_hosts)

        //let connectivity = make_connectivity_matrix(tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)
        let connectivity = makeConnectivityMatrix(tbHosts: tb_hosts, uuidReverseIndex: uuid_reverse_index)
        print("[ClusterLeader] Connectivity:", connectivity)

        let rings = extract_rings(connectivity: connectivity)
        print("[ClusterLeader] Rings:", rings)
        

        if let firstRing = rings.first {
            configure_ring(hosts: hosts, ips: ips, ring: firstRing)
        }
    }
}
