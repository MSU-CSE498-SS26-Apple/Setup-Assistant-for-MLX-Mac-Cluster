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

    private var configuredPeers = Set<String>()
    private var readyPeers = Set<String>()
    private let peerQueue = DispatchQueue(label: "com.clustersetup.leader.peers", qos: .userInitiated)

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
    func handleIncomingConnection(_ connection: NWConnection) {
        print("[ClusterLeader] Incoming peer connection — starting and handling")

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }

            switch state {
            case .failed(let err):
                print("[ClusterLeader] peer connection failed:", err)
                self.peerQueue.async { self.removePeer(for: connection) }

            case .cancelled:
                print("[ClusterLeader] peer connection cancelled")
                self.peerQueue.async { self.removePeer(for: connection) }

            default:
                break
            }
        }

        connection.start(queue: .main)
        handleConnection(connection)
    }

    private func handleConnection(_ connection: NWConnection) {
        receiveJSON(from: connection) { [weak self] json in
            guard let self else { return }
            guard let type = json["type"] as? String else { return }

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

            self.peerQueue.async { [weak self] in
                guard let self else { return }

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

                case "peer_ready":
                    if let id = json["node_id"] as? String {
                        print("[ClusterLeader] Peer ready: \(id)")
                        self.readyPeers.insert(id)
                    }

                case "peer_update":
                    guard let id = json["node_id"] as? String else { return }

                    let tbPortCount = (json["tb_ports"] as? [[String: Any]])?.count ?? -1
                    print("[Leader] peer_update from \(id) tb_ports=\(tbPortCount)")

                    if let idx = self.connectedPeers.firstIndex(where: { $0.info["node_id"] as? String == id }) {
                        var updated = self.connectedPeers[idx].info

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
                    
                case "thunderboltConfigured":
                    guard let uuid = json["uuid"] as? String,
                          let ip = json["ip"] as? String else { return }

                    print("[ClusterLeader] Peer TB configured:", ip)

                    if let idx = self.connectedPeers.firstIndex(where: {
                        $0.info["node_id"] as? String == uuid
                    }) {
                        self.connectedPeers[idx].info["ip_addresses"] = [ip]
                    }

                    configuredPeers.insert(uuid)

                    self.broadcastClusterState()

                default:
                    print("[ClusterLeader] Unknown message type: \(json)")
                }
            }
        }
    }

    private func broadcastClusterState() {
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
            print("[ClusterLeader] Removing peer node_id=\(removedNode) host=\(removedHost)")

            connectedPeers.remove(at: idx)
            broadcastClusterState()
        } else {
            print("[ClusterLeader] removePeer: connection not found in connectedPeers")
        }
    }


    private func registerSelf() {
        print("[ClusterLeader] getLocalIPAddresses() =", getLocalIPAddresses())
        let tbPortsPayload: [[String: Any]] =
            ClusterState.shared.thunderboltPorts.map { p in
            [
                "interface": p.interface,
                "portUUID": p.portUUID,
                "connectedToUUID": p.connectedToUUID as Any
            ]
        }

        let selfInfo: [String: Any] = [
            "node_id": nodeID,
            "device_name": SystemInfo.deviceName,
            "model_name": SystemInfo.modelName,
            "hostname": SystemInfo.hostName,
            "chip_name": SystemInfo.chipName,
            "unified_memory": SystemInfo.unifiedMemory,
            "operating_system": SystemInfo.operatingSystem,
            "ip_addresses": getLocalIPAddresses(),
            "ifaceMap": extract_interface(),
            "tb_ports": tbPortsPayload,
            "role": "leader",
            "is_self": true ]
        

        connectedPeers.append((connection: nil, info: selfInfo))
    }

    func getClusterStatus() -> [String: Any] {
        return [
            "total_peers": connectedPeers.count,
            "peers": connectedPeers
        ]
    }

    private func getLeaderIP() -> String {
        let worldSize = connectedPeers.count

        if worldSize <= 1 {
            return "127.0.0.1"
        }

        return "10.200.0.1"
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
                  name != "bridge0",
                  interface.ifa_addr.pointee.sa_family == UInt8(AF_INET)
            else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count),
                        nil, 0, NI_NUMERICHOST)

            let ip = String(cString: hostname)
            if ip.hasPrefix("192.168.") {
                addresses.append(ip)
            }
        }
        return addresses
    }

    func refreshSelfInfo() {
        print("[ClusterLeader] refreshSelfInfo() called, IPs =", getLocalIPAddresses())
        peerQueue.async { [weak self] in
            guard let self else { return }
            guard let idx = self.connectedPeers.firstIndex(where: { $0.connection == nil }) else { return }

            var updated = self.connectedPeers[idx].info
            updated["ip_addresses"] = self.getLocalIPAddresses()
            updated["ifaceMap"] = extract_interface()

            let tbPortsPayload: [[String: Any]] =
                ClusterState.shared.thunderboltPorts.map { p in
                    [
                        "interface": p.interface,
                        "portUUID": p.portUUID,
                        "connectedToUUID": p.connectedToUUID as Any
                    ]
                }
            updated["tb_ports"] = tbPortsPayload
            self.connectedPeers[idx].info = updated
            self.broadcastClusterState()
        }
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

    func launchCluster(scriptURL: URL) async{
        try? await Task.sleep(for: .seconds(2))
        do {
            try RuntimeManager.shared.ensureEnvironment()
        } catch {
            let msg = (error as NSError).localizedDescription
            print("[ClusterLeader] Runtime setup failed:", msg)
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .mlxLaunchError,
                    object: nil,
                    userInfo: ["jobID": "local", "nodeID": "leader", "message": msg]
                )
            }
            return
        
        }
        print("[ClusterLeader] Launching distributed MLX job...")

        let jobID = UUID().uuidString

        let originalScript: String
        do {
            originalScript = try String(contentsOf: scriptURL, encoding: .utf8)
        } catch {
            let msg = "Failed to read script: \((error as NSError).localizedDescription)"
            print("[ClusterLeader] \(msg)")
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .mlxLaunchError,
                    object: nil,
                    userInfo: ["jobID": "local", "nodeID": "leader", "message": msg]
                )
            }
            return
        }

        guard let scriptData = originalScript.data(using: .utf8) else {
            let msg = "Failed to encode script as UTF-8"
            print("[ClusterLeader] \(msg)")
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .mlxLaunchError,
                    object: nil,
                    userInfo: ["jobID": "local", "nodeID": "leader", "message": msg]
                )
            }
            return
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

        if let leader = sorted.first(where: { ($0.info["node_id"] as? String) == self.nodeID }),
           let nodeID = leader.info["node_id"] as? String,
           let hostname = leader.info["hostname"] as? String,
           let ips = leader.info["ip_addresses"] as? [String] {
            peersList.append(PeerInfo(nodeID: nodeID, hostname: hostname, ipAddresses: ips, rank: 0))
        }

        let others = sorted.filter { ($0.info["node_id"] as? String) != self.nodeID }

        for (index, peer) in others.enumerated() {
            guard let nodeID = peer.info["node_id"] as? String,
                  let hostname = peer.info["hostname"] as? String,
                  let ips = peer.info["ip_addresses"] as? [String]
            else { continue }
            peersList.append(PeerInfo(nodeID: nodeID, hostname: hostname, ipAddresses: ips, rank: index + 1))
        }
        
        if peersList.count == 2 {

            print("[ClusterLeader] Preparing deterministic Thunderbolt networking...")

            let cablePairs = buildCablePairs(from: connectedPeers)

            guard let pair = cablePairs.first else {
                print("[ClusterLeader] No cable pairs found")
                return
            }

            let subnetIndex = 0
            do {
                try await ThunderboltPreflight.shared.configureInterface(
                    interface: pair.ifaceA,
                    subnetIndex: subnetIndex,
                    isFirstInPair: true
                )

                let leaderIP = "192.168.\(subnetIndex).1"

                if let idx = connectedPeers.firstIndex(where: {
                    $0.info["node_id"] as? String == self.nodeID
                }) {
                    connectedPeers[idx].info["ip_addresses"] = [leaderIP]
                }

            } catch {
                print("[ClusterLeader] Leader TB config failed:", error)
                return
            }

            // Send peer its assignment
            let peerNode = peersList.first { $0.rank == 1 }

            if let peerNode,
               let connection = connectedPeers.first(where: {
                   $0.info["node_id"] as? String == peerNode.nodeID
               })?.connection {

                let payload: [String: Any] = [
                    "type": "configureThunderbolt",
                    "interface": pair.ifaceB,
                    "subnetIndex": subnetIndex,
                    "isFirstInPair": false
                ]

                sendJSON(payload, over: connection)
            }

            print("[ClusterLeader] Thunderbolt configuration sent to peer.")

            let expectedPeerIDs = Set(
                peersList
                    .filter { $0.nodeID != self.nodeID }
                    .map { $0.nodeID }
            )

            print("[ClusterLeader] Waiting for peer Thunderbolt confirmation...")

            while configuredPeers != expectedPeerIDs {
                try? await Task.sleep(nanoseconds: 200_000_000) // 0.2 sec
            }

            print("[ClusterLeader] All peers configured.")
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
    
    private func buildCablePairs(from peers: [(connection: NWConnection?, info: [String: Any])]) -> [(rankA: Int, ifaceA: String, rankB: Int, ifaceB: String)] {

        var pairs: [(Int, String, Int, String)] = []

        let sorted = peers.sorted {
            ($0.info["node_id"] as? String ?? "") <
            ($1.info["node_id"] as? String ?? "")
        }

        for (rank, peer) in sorted.enumerated() {

            guard let ports = peer.info["tb_ports"] as? [[String: Any]] else { continue }

            for port in ports {
                guard
                    let iface = port["interface"] as? String,
                    let localUUID = port["portUUID"] as? String,
                    let remoteUUID = port["connectedToUUID"] as? String
                else { continue }

                for (otherRank, otherPeer) in sorted.enumerated() {
                    if otherRank == rank { continue }

                    guard let otherPorts = otherPeer.info["tb_ports"] as? [[String: Any]] else { continue }

                    if otherPorts.contains(where: {
                        ($0["portUUID"] as? String) == remoteUUID &&
                        ($0["connectedToUUID"] as? String) == localUUID
                    }) {
                        pairs.append((rank, iface, otherRank, iface))
                    }
                }
            }
        }

        return pairs
    }

}
