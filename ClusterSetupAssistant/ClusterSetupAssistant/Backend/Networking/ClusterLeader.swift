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
    private var launchReadyPeers = Set<String>()
    private var tbMonitor: ThunderboltMonitor?
    private var latestTBPorts: [TBPort] = []

    // Continuations resumed when a peer replies with thunderboltConfigured
    private var pendingTBConfirmations: [String: CheckedContinuation<String, Never>] = [:]
    
    init(nodeID: String, devices: Devices) {
        self.nodeID = nodeID
        self.devices = devices
    }

    func start() {
        print("[ClusterLeader] start() — registering self and broadcasting initial state")

        ClusterState.shared.setLocalNodeID(self.nodeID)

        registerSelf()

        let monitor = ThunderboltMonitor { [weak self] (ports: [TBPort]) in
            guard let self else { return }
            self.latestTBPorts = ports
            self.refreshSelfInfo()
            self.broadcastClusterState()
        }

        monitor.start()
        self.tbMonitor = monitor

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
                        
                        if statusMessage.status == .starting {
                               peerQueue.async {
                                   self.launchReadyPeers.insert(statusMessage.nodeID)
                               }
                           }
                        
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
                    "cluster_size": self.connectedPeers.count,
                    "leader_node_id": self.nodeID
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

                print("[ClusterLeader] Peer TB configured:", uuid, "->", ip)

                if let idx = self.connectedPeers.firstIndex(where: {
                    $0.info["node_id"] as? String == uuid
                }) {
                    var ips = self.connectedPeers[idx].info["ip_addresses"] as? [String] ?? []
                    ips.append(ip)
                    self.connectedPeers[idx].info["ip_addresses"] = ips
                }

                self.peerQueue.sync {
                    if let continuation = self.pendingTBConfirmations.removeValue(forKey: uuid) {
                        continuation.resume(returning: ip)
                    }
                }
                if let index = GraphState.shared.graph?.nodes.firstIndex(where: { $0.hostUUID == uuid }) {
                    GraphState.shared.graph?.nodes[index].ip = ip
                }

            default:
                print("[ClusterLeader] Unknown message type: \(json)")
            }
        }
    }
    
    private func broadcastClusterState() {
        let clusterData: [String: Any] = [
            "type": "cluster_update",
            "leader_node_id": self.nodeID,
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
        let worldSize = connectedPeers.count
        if worldSize <= 1 { return "127.0.0.1" }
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
            if !ip.hasPrefix("127.") {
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
    
    func launchCluster(scriptURL: URL) async {
        
        launchReadyPeers.removeAll()

        try? await Task.sleep(for: .seconds(1))

        guard let graph = GraphState.shared.graph else {
            print("[ClusterLeader] Graph unavailable")
            return
        }

        guard graph.nodes.count >= 1 else {
            print("[ClusterLeader] No nodes in graph — cannot launch")
            return
        }

        let isSingleNode = graph.nodes.count == 1
        if isSingleNode {
            print("[ClusterLeader] Single-node mode — launching locally")
        }

        do {
            try RuntimeManager.shared.ensureEnvironment()
        } catch {
            print("[ClusterLeader] Runtime setup failed:", error.localizedDescription)
            return
        }

        guard
            let scriptString = try? String(contentsOf: scriptURL),
            let scriptData = scriptString.data(using: .utf8)
        else {
            print("[ClusterLeader] Failed to read script")
            return
        }

        let jobID = UUID().uuidString

        let jobConfig = JobConfig(
            jobID: jobID,
            scriptBase64: scriptData.base64EncodedString(),
            scriptName: scriptURL.lastPathComponent,
            arguments: [],
            environment: [:],
            assets: (try? collectAssets(from: scriptURL.deletingLastPathComponent())) ?? []
        )

        let ringNodes = computeRingNodes(from: graph)
        GraphState.shared.graph?.nodes = ringNodes 

        var peersList: [PeerInfo] = []

        for (rank, node) in ringNodes.enumerated() {
            peersList.append(
                PeerInfo(
                    nodeID: node.hostUUID,
                    hostname: node.name,
                    ipAddresses: node.ip.isEmpty ? [] : [node.ip],
                    rank: rank
                )
            )
        }

        guard let myRank = peersList.first(where: { $0.nodeID == self.nodeID })?.rank else {
            print("[ClusterLeader] Could not determine my rank")
            return
        }

        if !isSingleNode {
            var leaderConfigs: [(interface: String, ip: String, peerIP: String)] = []
            var peerConfigs: [String: [(interface: String, ip: String, peerIP: String)]] = [:]
            var configuredLeaderInterfaces = Set<String>()

            for edge in graph.edges {
                let nodeA = ringNodes[edge.from]
                let nodeB = ringNodes[edge.to]
                let edgeKey = "\(nodeA.hostUUID)-\(nodeB.hostUUID)"

                if nodeA.hostUUID == self.nodeID {
                    let reverseKey = "\(nodeB.hostUUID)-\(nodeA.hostUUID)"
                    if let assignment = graph.ipAssignments?[nodeA.hostUUID]?[edgeKey]
                                     ?? graph.ipAssignments?[nodeA.hostUUID]?[reverseKey],
                       configuredLeaderInterfaces.insert(assignment.interface).inserted {
                        let peerIP = graph.ipAssignments?[nodeB.hostUUID]?[edgeKey]?.ip
                                  ?? graph.ipAssignments?[nodeB.hostUUID]?[reverseKey]?.ip ?? ""
                        leaderConfigs.append((assignment.interface, assignment.ip, peerIP))
                    }
                }

                if nodeB.hostUUID == self.nodeID {
                    let reverseKey = "\(nodeA.hostUUID)-\(nodeB.hostUUID)"
                    if let assignment = graph.ipAssignments?[nodeB.hostUUID]?[edgeKey]
                                     ?? graph.ipAssignments?[nodeB.hostUUID]?[reverseKey],
                       configuredLeaderInterfaces.insert(assignment.interface).inserted {
                        let peerIP = graph.ipAssignments?[nodeA.hostUUID]?[edgeKey]?.ip
                                  ?? graph.ipAssignments?[nodeA.hostUUID]?[reverseKey]?.ip ?? ""
                        leaderConfigs.append((assignment.interface, assignment.ip, peerIP))
                    }
                }

                if nodeA.hostUUID != self.nodeID {
                    let reverseKey = "\(nodeB.hostUUID)-\(nodeA.hostUUID)"
                    if let assignment = graph.ipAssignments?[nodeA.hostUUID]?[edgeKey]
                                     ?? graph.ipAssignments?[nodeA.hostUUID]?[reverseKey] {
                        let peerIP = graph.ipAssignments?[nodeB.hostUUID]?[edgeKey]?.ip
                                  ?? graph.ipAssignments?[nodeB.hostUUID]?[reverseKey]?.ip ?? ""
                        peerConfigs[nodeA.hostUUID, default: []].append((assignment.interface, assignment.ip, peerIP))
                    }
                }

                if nodeB.hostUUID != self.nodeID {
                    let reverseKey = "\(nodeA.hostUUID)-\(nodeB.hostUUID)"
                    if let assignment = graph.ipAssignments?[nodeB.hostUUID]?[edgeKey]
                                     ?? graph.ipAssignments?[nodeB.hostUUID]?[reverseKey] {
                        let peerIP = graph.ipAssignments?[nodeA.hostUUID]?[edgeKey]?.ip
                                  ?? graph.ipAssignments?[nodeA.hostUUID]?[reverseKey]?.ip ?? ""
                        peerConfigs[nodeB.hostUUID, default: []].append((assignment.interface, assignment.ip, peerIP))
                    }
                }
            }

            // Configure leader's own interfaces — one batched osascript call
            let leaderScript = leaderConfigs.map { c in
                """
                /sbin/ifconfig bridge0 down 2>/dev/null || true
                /sbin/ifconfig \(c.interface) inet \(c.ip) netmask 255.255.255.252
                /sbin/route change \(c.peerIP) -interface \(c.interface) 2>/dev/null || true
                """
            }.joined(separator: "\n")

            try? await ThunderboltPreflight.shared.runAdminScript(leaderScript)

            for config in leaderConfigs {
                print("[ClusterLeader] Own interface configured:", config.interface, "->", config.ip)

                peerQueue.sync {
                    if let idx = self.connectedPeers.firstIndex(where: { $0.connection == nil }) {
                        self.connectedPeers[idx].info["ip_addresses"] = [config.ip]
                    }
                }

                if let index = GraphState.shared.graph?.nodes.firstIndex(where: {
                    $0.hostUUID == self.nodeID
                }) {
                    GraphState.shared.graph?.nodes[index].ip = config.ip
                }
            }

            // Send one script per peer — one popup per machine
            let peersNeedingConfig = Set(peerConfigs.keys)
            for (peerID, configs) in peerConfigs {
                guard let connection = connectedPeers.first(where: {
                    $0.info["node_id"] as? String == peerID
                })?.connection else { continue }

                let script = configs.map { c in
                    """
                    /sbin/ifconfig bridge0 down 2>/dev/null || true
                    /sbin/ifconfig \(c.interface) inet \(c.ip) netmask 255.255.255.252
                    /sbin/route change \(c.peerIP) -interface \(c.interface) 2>/dev/null || true
                    """
                }.joined(separator: "\n")

                print("[ClusterLeader] Sending configureThunderbolt to", peerID, "(\(configs.count) interface(s))")
                sendJSON([
                    "type": "configureThunderbolt",
                    "script": script
                ], over: connection)
            }

            print("[ClusterLeader] Waiting for TB confirmation from \(peersNeedingConfig.count) peer(s)...")
            await withTaskGroup(of: Void.self) { group in
                for peerID in peersNeedingConfig {
                    group.addTask {
                        let ip = await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
                            self.peerQueue.sync {
                                self.pendingTBConfirmations[peerID] = continuation
                            }
                        }
                        print("[ClusterLeader] TB confirmed for", peerID, "ip:", ip)
                    }
                }
            }
            print("[ClusterLeader] All peers confirmed TB configuration — proceeding to launch")

            try? await Task.sleep(for: .milliseconds(500))
            
            if let graph = GraphState.shared.graph {
                do {
                    let data = try JSONEncoder().encode(graph)
                    let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]

                    var message = json
                    message["type"] = "graph_update"

                    for (connection, _) in connectedPeers {
                        if let connection {
                            sendJSON(message, over: connection)
                        }
                    }

                    print("[ClusterLeader] Sent graph_update to peers")
                } catch {
                    print("Failed to send graph_update:", error)
                }
            }

            peerQueue.sync {
                for i in peersList.indices {
                    let nodeID = peersList[i].nodeID
                    if let ips = self.connectedPeers.first(where: {
                        $0.info["node_id"] as? String == nodeID
                    })?.info["ip_addresses"] as? [String] {
                        peersList[i] = PeerInfo(
                            nodeID: peersList[i].nodeID,
                            hostname: peersList[i].hostname,
                            ipAddresses: ips,
                            rank: peersList[i].rank
                        )
                    }
                }
            }
        }

        let clusterConfig = ClusterConfig(
            worldSize: peersList.count,
            masterAddr: peersList.first?.ipAddresses.first ?? "127.0.0.1",
            masterPort: 32323
        )

        // send launch to peers first
        for peer in peersList {
            if peer.nodeID == self.nodeID { continue }

            let launchMessage = MLXLaunchMessage(
                type: .launch,
                protocolVersion: 1,
                job: jobConfig,
                cluster: clusterConfig,
                node: NodeConfig(
                    rank: peer.rank,
                    nodeID: peer.nodeID,
                    hostname: peer.hostname
                ),
                peers: peersList
            )

            if let connection = connectedPeers.first(where: {
                $0.info["node_id"] as? String == peer.nodeID
            })?.connection {
                sendLaunchMessage(launchMessage, over: connection)
            }
        }

        print("[ClusterLeader] Waiting for peers to start MLX...")

        // wait for peer runtime to start
        while launchReadyPeers.count < peersList.count - 1 {
            try? await Task.sleep(for: .milliseconds(100))
        }

        print("[ClusterLeader] All peers started — launching leader rank")

        // now launch leader
        if let selfPeer = peersList.first(where: { $0.nodeID == self.nodeID }) {

            let launchMessage = MLXLaunchMessage(
                type: .launch,
                protocolVersion: 1,
                job: jobConfig,
                cluster: clusterConfig,
                node: NodeConfig(
                    rank: selfPeer.rank,
                    nodeID: selfPeer.nodeID,
                    hostname: selfPeer.hostname
                ),
                peers: peersList
            )

            let runner = MLXJobRunner()
            try? runner.start(launch: launchMessage)
        }

        scriptURL.stopAccessingSecurityScopedResource()
        print("[ClusterLeader] Distributed launch complete.")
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
    
    private func buildCablePairs(
        from tbHosts: [TBHost]
    ) -> [(rankA: Int, ifaceA: String, rankB: Int, ifaceB: String)] {
        
        let sorted = tbHosts.sorted { $0.hostUUID < $1.hostUUID }
        var pairs: [(rankA: Int, ifaceA: String, rankB: Int, ifaceB: String)] = []
        
        for (rankA, hostA) in sorted.enumerated() {
            for portA in hostA.ports {
                guard let connectedToUUID = portA.connectedToUUID else { continue }
                for (rankB, hostB) in sorted.enumerated() {
                    if rankB <= rankA { continue }
                    for portB in hostB.ports {
                        guard let back = portB.connectedToUUID else { continue }
                        if portB.portUUID == connectedToUUID && back == portA.portUUID {
                            pairs.append((rankA, portA.interface, rankB, portB.interface))
                        }
                    }
                }
            }
        }
        
        return pairs
    }
    
    private func computeRingNodes(from graph: GraphModel) -> [HostInfo] {

        let nodes = graph.nodes
        guard nodes.count > 1 else { return nodes }
        
        var adj: [Int: Set<Int>] = [:]

        for edge in graph.edges where edge.type == "thunderbolt" {
            adj[edge.from, default: []].insert(edge.to)
            adj[edge.to, default: []].insert(edge.from)
        }

        var visited: Set<Int> = []
        var order: [Int] = []

        var current = 0
        visited.insert(current)
        order.append(current)

        while order.count < nodes.count {

            guard let neighbors = adj[current] else { break }

            if let next = neighbors.first(where: { !visited.contains($0) }) {
                visited.insert(next)
                order.append(next)
                current = next
            } else {
                break
            }
        }

        if order.count != nodes.count {
            print("[ClusterLeader] Could not build deterministic ring — falling back to node order")
            return nodes
        }

        return order.map { nodes[$0] }
    }
}
