//
//  ClusterLeader.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Network
import Foundation
import ServiceManagement

private func ts() -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f.string(from: Date())
}

final class ClusterLeader {
    
    // MARK: - Properties

    // Identity
    private let nodeID: String
    var name: String = ""
    
    // Connections
    private var connectedPeers: [(connection: NWConnection?, info: [String: Any])] = []
    var devices: Devices

    // Synchronization / State Tracking
    private var configuredPeers = Set<String>()
    private var readyPeers = Set<String>()

    // Thunderbolt
    private var tbMonitor: ThunderboltMonitor?
    private var latestTBPorts: [TBPort] = []
    private var pendingTBConfirmations: [String: CheckedContinuation<String, Never>] = [:]
    private var thunderboltConfigured = false

    // Relaunch Cache
    private struct LastLaunchConfig {
        let peersList: [PeerInfo]
        let clusterConfig: ClusterConfig
        let folderURL: URL
        let entryPointURL: URL
        let profile: MemoryProfile
    }
    private var lastLaunchConfig: LastLaunchConfig?
    
    // Telemetry
    private var telemetryTimer: Timer?
    
    
    // xpc
    private var _helperConnection: NSXPCConnection?
    private let connectionLock = NSLock()
    static let helperServiceName = "edu.msu.cse.capstone.ClusterSetupAssistant.Helper"
    static var helperServicePlist: String { helperServiceName + ".plist" }
    
    
    // screen sync
    private weak var navigationManager: NavigationManager?
    
    private weak var pythonEnvironment: PythonEnvironment?

    
    
    // MARK: - Lifecycle

    init(nodeID: String, devices: Devices) {
        // Register root helper for ip commands
        let daemonService = SMAppService.daemon(plistName: Self.helperServicePlist)
        do {
            if daemonService.status == .notRegistered {
                try daemonService.register()
            }
        } catch {
            print("[XPC] Daemon registration failed:", error)
        }
        
        self.nodeID = nodeID
        self.devices = devices
    }
    
    private func helperConnection() -> NSXPCConnection {
        connectionLock.lock()
        defer { connectionLock.unlock() }

        if let existing = _helperConnection {
            return existing
        }

        let conn = NSXPCConnection(machServiceName: Self.helperServiceName,
                                   options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)

        conn.invalidationHandler = { [weak self] in
            print("[XPC] Connection invalidated")
            self?.clearConnection()
        }
        conn.interruptionHandler = { [weak self] in
            print("[XPC] Connection interrupted — helper may have crashed")
            self?.clearConnection()
        }

        conn.resume()
        _helperConnection = conn
        return conn
    }

    private func clearConnection() {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        _helperConnection?.invalidate()
        _helperConnection = nil
    }

    private func makeHelperProxy(errorHandler: @escaping (Error) -> Void) -> HelperProtocol? {
        let conn = helperConnection()
        return conn.remoteObjectProxyWithErrorHandler { [weak self] error in
            print("[XPC] Helper proxy error:", error)
            self?.clearConnection()
            errorHandler(error)
        } as? HelperProtocol
    }

    func start() {
        print("[ClusterLeader] start() — registering self and broadcasting initial state")
        
        // Start telemetry monitors (GPU, memory, thermals, network throughput)
        GPUMonitor.shared.startMonitor()
        MemoryMonitor.shared.startMonitor()
        ThermalMonitor.shared.startMonitor()
        ThroughputMonitor.shared.startMonitor()

        ClusterState.shared.setLocalNodeID(self.nodeID)

        // Add this node to connectedPeers
        registerSelf()

        // Start listening for Thunderbolt topology changes
        let monitor = ThunderboltMonitor { [weak self] (ports: [TBPort]) in
            guard let self else { return }
            self.latestTBPorts = ports
            ClusterState.shared.thunderboltPorts = ports
            self.refreshSelfInfo()
        }

        monitor.start()
        self.tbMonitor = monitor

        // Periodically refresh telemetry + IPs
        self.telemetryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.refreshSelfInfo()
        }

        // Initial broadcast so peers know leader exists
        broadcastClusterState()
    }
    
    // MARK: - Connection Handling

    // The connection handler passed to DiscoveryService.becomeLeader(onConnection:).
    func handleIncomingConnection(_ connection: NWConnection) {
        print("[ClusterLeader] Incoming peer connection — starting and handling")

        // Monitor connection lifecycle
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }

            switch state {
            case .failed(let err):
                // Remove peer if connection breaks
                print("[ClusterLeader] peer connection failed:", err)
                DispatchQueue.main.async { self.removePeer(for: connection) }

            case .cancelled:
                print("[ClusterLeader] peer connection cancelled")
                DispatchQueue.main.async { self.removePeer(for: connection) }

            default:
                break
            }
        }

        connection.start(queue: .main)
        
        // Begin reading messages from this peer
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

            switch type {
            case "hello":
                // Peer introduces itself
                
                guard let id = json["node_id"] as? String else { return }

                if let tbPorts = json["tb_ports"] as? [[String: Any]] {
                    print("[ClusterLeader] hello from \(id) — tb_ports: \(tbPorts.count)")
                } else {
                    print("[ClusterLeader] hello from \(id) — no tb_ports")
                }

                // Prevent duplicate connections
                guard !self.connectedPeers.contains(where: {
                    $0.info["node_id"] as? String == id
                }) else {
                    print("[ClusterLeader] Duplicate peer ignored: \(id)")
                    return
                }

                // Store peer metadata
                var deviceInfo = json
                deviceInfo.removeValue(forKey: "type")
                self.connectedPeers.append((connection: connection, info: deviceInfo))

                // Send acknowledgment so peer knows cluster info
                sendJSON([
                    "type": "ack",
                    "cluster_size": self.connectedPeers.count,
                    "leader_node_id": self.nodeID
                ], over: connection)

                // Notify everyone of updated cluster
                self.broadcastClusterState()

            case "peer_ready":
                if let id = json["node_id"] as? String {
                    print("[ClusterLeader] Peer ready: \(id)")
                    self.readyPeers.insert(id)
                }

            case "peer_update":
                // Peer sends updated TB ports, IPs, telemetry, etc.
                
                guard let id = json["node_id"] as? String else { return }

                let tbPortCount = (json["tb_ports"] as? [[String: Any]])?.count ?? -1
                print("[Leader] peer_update from \(id) tb_ports=\(tbPortCount)")

                // Find existing peer entry
                if let idx = self.connectedPeers.firstIndex(where: { $0.info["node_id"] as? String == id }) {
                    var updated = self.connectedPeers[idx].info

                    // Merge updated fields (partial updates)
                    if let tbPorts = json["tb_ports"] as? [[String: Any]] {
                        updated["tb_ports"] = tbPorts
                    }
                    if let ifaceMap = json["ifaceMap"] as? String {
                        updated["ifaceMap"] = ifaceMap
                    }
                    if let ips = json["ip_addresses"] as? [String] {
                        updated["ip_addresses"] = ips
                    }

                    // Telemetry data
                    if let telemetry = json["telemetry"] as? [String: Any] {
                        updated["telemetry"] = telemetry
                    }

                    // Save update
                    self.connectedPeers[idx].info = updated
                    
                    // Broadcast to all peers (sync cluster view)
                    self.broadcastClusterState()
                    
                } else {
                    print("[Leader] peer_update for unknown id \(id) (maybe already removed)")
                }

            case "thunderboltConfigured":
                // Peer confirms TB setup completed
                
                guard let uuid = json["uuid"] as? String,
                      let ip = json["ip"] as? String else { return }

                print("[ClusterLeader] Peer TB configured:", uuid, "->", ip)

                // Update stored IP for that peer
                if let idx = self.connectedPeers.firstIndex(where: {
                    $0.info["node_id"] as? String == uuid
                }) {
                    self.connectedPeers[idx].info["ip_addresses"] = [ip]
                }

                // Resume continuation waiting for this peer
                if let continuation = self.pendingTBConfirmations.removeValue(forKey: uuid) {
                    continuation.resume(returning: ip)
                }

                if let index = GraphState.shared.graph?.nodes.firstIndex(where: { $0.hostUUID == uuid }) {
                    GraphState.shared.graph?.nodes[index].ip = ip
                }
                
            case "request_continue":
                guard let nodeID = json["node_id"] as? String else { return }
                print("[ClusterLeader] Received request_continue from \(nodeID)")
                self.broadcastContinuePressed(by: nodeID)
                
            case "request_launch_screen":
                guard let nodeID = json["node_id"] as? String else { return }
                print("[ClusterLeader] Received request_launch_screen from \(nodeID)")
                //self.broadcastLaunchScreen(by: nodeID)
                self.broadcastViewChange(to: .launch, pressedBy: nodeID)
                
            case "request_graph_screen":
                guard let nodeID = json["node_id"] as? String else { return }
                print("[ClusterLeader] Received request_graph_screen from \(nodeID)")
                //self.broadcastLaunchScreen(by: nodeID)
                self.broadcastViewChange(to: .graph, pressedBy: nodeID)
            
            case "launch_request":
                guard
                    let scriptBase64 = json["script_base64"] as? String,
                    let scriptRelativePath = json["script_relative_path"] as? String,
                    let rawAssets = json["assets"] as? [[String: String]]
                else { return }

                print("[ClusterLeader] Received launch_request from peer")

                // build graph if leader doesn't have one yet (peer clicked continue)
                if GraphState.shared.graph == nil {
                    let peers = ClusterState.shared.peers
                    let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
                    let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)
                    if let graph = try? FinalGraph.buildGraph(nodes: nodes, tbHosts: tbHosts) {
                        GraphState.shared.update(graph: graph)
                        print("[ClusterLeader] Built graph on demand for peer-initiated launch")
                    }
                }

                let jobID = UUID().uuidString
                let assets = rawAssets.compactMap { dict -> AssetFile? in
                    guard let path = dict["relativePath"],
                          let data = dict["base64Data"] else { return nil }
                    return AssetFile(relativePath: path, base64Data: data)
                }

                let profileString = json["performance_profile"] as? String ?? MemoryProfile.balanced.rawValue
                let initiatorNodeID = json["initiator_node_id"] as? String

                let jobConfig = JobConfig(
                    jobID: jobID,
                    scriptBase64: scriptBase64,
                    scriptRelativePath: scriptRelativePath,
                    arguments: [],
                    environment: [:],
                    assets: assets,
                    performanceProfile: profileString
                )

                Task {
                    await self.launchWithJobConfig(jobConfig, initiatorNodeID: initiatorNodeID)
                }

            default:
                print("[ClusterLeader] Unknown message type: \(json)")
            }
        }
    }
    
    // MARK: - Messaging
    
    func broadcastContinuePressed(by nodeID: String) {
        let message: [String: Any] = [
            "type": "continue_pressed",
            "node_id": nodeID
        ]
        for (connection, _) in connectedPeers {
            guard let connection else { continue }
            sendJSON(message, over: connection)
        }
        DispatchQueue.main.async {
            ClusterState.shared.continuePressedByNode = nodeID
        }
        
        if nodeID != self.nodeID {
            navigationManager?.navigateTo(.graph)
        }
        
        print("[ClusterLeader] Broadcasted continue_pressed by \(nodeID)")
    }
    
    func broadcastLaunchScreen(by nodeID: String) {
        let message: [String: Any] = [
            "type": "launch_screen",
            "node_id": nodeID
        ]
        for (connection, _) in connectedPeers {
            guard let connection else { continue }
            sendJSON(message, over: connection)
        }

        if nodeID != self.nodeID {
            navigationManager?.navigateTo(.launch)
        }
        
        print("[ClusterLeader] Broadcasted launch_screen by \(nodeID)")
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
            latestTBPorts.map { p in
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
            "macOS_version": SystemInfo.operatingSystem,
            "ip_addresses": getLocalIPAddresses(),
            "ifaceMap": extract_interface(),
            "tb_ports": tbPortsPayload,
            "role": "leader",
            "is_self": true,

            // Telemetry data key
            "telemetry": [
                "gpu": GPUMonitor.shared.gpuString,
                "mem": MemoryMonitor.shared.memoryUsageString,
                "bw": MemoryMonitor.shared.bandwidthPercentString,
                "thermals": ThermalMonitor.shared.thermalStateString,
                "thermal_warning": ThermalMonitor.shared.thermalState == .serious || ThermalMonitor.shared.thermalState == .critical,
                "send_rate": ThroughputMonitor.shared.sendRateString,
                "receive_rate": ThroughputMonitor.shared.receiveRateString
            ]
        ]

        connectedPeers.append((connection: nil, info: selfInfo))
    }

    func getClusterStatus() -> [String: Any] {
        return [
            "total_peers": connectedPeers.count,
            "peers": connectedPeers
        ]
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

    /// Refreshes the leader's own entry in connectedPeers and broadcasts the updated cluster state.
    /// Passing `ports` to avoid reading stale state
    func refreshSelfInfo(ports: [TBPort]? = nil) {
        if let ports { latestTBPorts = ports }
        let activePorts = latestTBPorts
        print("[ClusterLeader] refreshSelfInfo() — \(activePorts.count) port(s), \(activePorts.filter { $0.connectedToUUID != nil }.count) connected, IPs =", getLocalIPAddresses())
        guard let idx = connectedPeers.firstIndex(where: { $0.connection == nil }) else { return }

        var updated = connectedPeers[idx].info
        updated["ip_addresses"] = getLocalIPAddresses()
        updated["ifaceMap"] = extract_interface()

        let tbPortsPayload: [[String: Any]] =
            latestTBPorts.map { p in
                [
                    "interface": p.interface,
                    "portUUID": p.portUUID,
                    "connectedToUUID": p.connectedToUUID as Any
                ]
            }
        updated["tb_ports"] = tbPortsPayload

        updated["telemetry"] = [
            "gpu": GPUMonitor.shared.gpuString,
            "mem": MemoryMonitor.shared.memoryUsageString,
            "bw": MemoryMonitor.shared.bandwidthPercentString,
            "thermals": ThermalMonitor.shared.thermalStateString,
            "thermal_warning": ThermalMonitor.shared.thermalState == .serious || ThermalMonitor.shared.thermalState == .critical,
            "send_rate": ThroughputMonitor.shared.sendRateString,
            "receive_rate": ThroughputMonitor.shared.receiveRateString
        ]

        connectedPeers[idx].info = updated
        broadcastClusterState()
    }


    private func sendRawData(_ data: Data, over connection: NWConnection) {
        var length = UInt32(data.count).bigEndian
        let header = Data(bytes: &length, count: 4)
        connection.send(content: header + data, completion: .contentProcessed { error in
            if let error { print("[ClusterLeader] Send error:", error) }
        })
    }
    
    // MARK: - Launch
    
    func launchWithJobConfig(_ jobConfig: JobConfig, initiatorNodeID: String? = nil) async {
        guard let graph = GraphState.shared.graph,
              graph.nodes.count >= 1 else {
            print("[ClusterLeader] launchWithJobConfig: graph unavailable")
            return
        }

        let isSingleNode = graph.nodes.count == 1
        let ringNodes = graph.nodes

        // configure TB interfaces (needed when peer initiated the launch)
        if !isSingleNode && !thunderboltConfigured {
            await configureThunderbolt(for: graph, ringNodes: ringNodes)
            thunderboltConfigured = true
        }

        // Determine rank offset so the initiating device is rank 0.
        let n = ringNodes.count
        let startIdx = initiatorNodeID.flatMap { id in ringNodes.firstIndex(where: { $0.hostUUID == id }) } ?? 0

        // refresh IPs after TB configuration
        var peersList: [PeerInfo] = []
        for (i, node) in ringNodes.enumerated() {
            let rank = (i - startIdx + n) % n
            let freshIPs = connectedPeers.first(where: {
                $0.info["node_id"] as? String == node.hostUUID
            })?.info["ip_addresses"] as? [String] ?? (node.ip.isEmpty ? [] : [node.ip])
            peersList.append(PeerInfo(
                nodeID: node.hostUUID,
                hostname: node.name,
                ipAddresses: freshIPs,
                rank: rank
            ))
        }

        guard let _ = peersList.first(where: { $0.nodeID == self.nodeID }) else {
            print("[ClusterLeader] Could not determine my rank")
            return
        }

        let clusterConfig = ClusterConfig(
            worldSize: peersList.count,
            masterAddr: peersList.first?.ipAddresses.first ?? "127.0.0.1",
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

            if peer.nodeID == self.nodeID {
                do {
                    let profile = MemoryProfile(rawValue: jobConfig.performanceProfile) ?? .balanced
                    try RuntimeManager.shared.launch(launchMessage, profile: profile)
                } catch {
                    print("[ClusterLeader] launchWithJobConfig local launch failed:", error)
                }
            } else {
                if let connection = connectedPeers.first(where: {
                    $0.info["node_id"] as? String == peer.nodeID
                })?.connection {
                    do {
                        let data = try JSONEncoder().encode(launchMessage)
                        sendRawData(data, over: connection)
                    } catch {
                        print("[ClusterLeader] launchWithJobConfig serialize failed:", error)
                    }
                }
            }
        }

        print("[ClusterLeader] launchWithJobConfig complete")
    }
    
    private func configureThunderbolt(for graph: GraphModel, ringNodes: [HostInfo]) async {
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

        let peerIPs = connectedPeers.compactMap { ($0.info["ip_addresses"] as? [String])?.first }.joined(separator: " ")
        let leaderBridgeCleanup = leaderConfigs.map { "  /sbin/ifconfig bridge0 deletem \($0.interface) 2>/dev/null || true" }.joined(separator: "\n")

        let leaderScript = """
        PEER_IPS="\(peerIPs)"
        for route in $(netstat -rn | grep '192\\.168' | awk '{print $1}'); do
          SKIP=0
          for peer_ip in $PEER_IPS; do
            if [ "$route" = "$peer_ip" ]; then SKIP=1; break; fi
          done
          if [ $SKIP -eq 1 ]; then continue; fi
          /sbin/route delete $route 2>/dev/null || true
        done
        \(leaderBridgeCleanup)
        /sbin/ifconfig bridge0 destroy 2>/dev/null || true
        sleep 0.5
        """ + leaderConfigs.map { c in """

        /sbin/ifconfig \(c.interface) -alias 2>/dev/null || true
        /sbin/ifconfig \(c.interface) inet \(c.ip) netmask 255.255.255.252
        COUNT=0
        while ! /sbin/ifconfig \(c.interface) | grep -q "status: active"; do
          sleep 0.2; COUNT=$((COUNT+1))
          if [ $COUNT -gt 25 ]; then break; fi
        done
        /sbin/route add -net 192.168.0.0/30 -interface \(c.interface) 2>/dev/null || true
        COUNT=0
        while true; do
          if /sbin/route -n get \(c.peerIP) >/dev/null 2>&1; then
            /sbin/route change \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
          else
            /sbin/route add \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
          fi
          sleep 0.2; COUNT=$((COUNT+1))
          if [ $COUNT -gt 10 ]; then break; fi
        done
        echo "[TB] READY \(c.interface)"
        """ }.joined(separator: "\n")
        
        let scriptsToSend: [(peerID: String, connection: NWConnection, script: String)] =
            peerConfigs.compactMap { peerID, configs in
                guard let connection = connectedPeers.first(where: {
                    $0.info["node_id"] as? String == peerID
                })?.connection else { return nil }

                let peerControlIP = (connectedPeers.first(where: {
                    $0.info["node_id"] as? String == peerID
                })?.info["ip_addresses"] as? [String])?.first ?? ""

                let bridgeCleanup = configs.map { "  /sbin/ifconfig bridge0 deletem \($0.interface) 2>/dev/null || true" }.joined(separator: "\n")

                let script = """
                CONTROL_IP="\(peerControlIP)"
                for route in $(netstat -rn | grep '192\\.168' | awk '{print $1}'); do
                  if [ "$route" = "$CONTROL_IP" ]; then continue; fi
                  /sbin/route delete $route 2>/dev/null || true
                done
                \(bridgeCleanup)
                /sbin/ifconfig bridge0 destroy 2>/dev/null || true
                sleep 0.5
                """ + configs.map { c in """

                /sbin/ifconfig \(c.interface) -alias 2>/dev/null || true
                /sbin/ifconfig \(c.interface) inet \(c.ip) netmask 255.255.255.252
                COUNT=0
                while ! /sbin/ifconfig \(c.interface) | grep -q "status: active"; do
                  sleep 0.2; COUNT=$((COUNT+1))
                  if [ $COUNT -gt 25 ]; then break; fi
                done
                /sbin/route add -net 192.168.0.0/30 -interface \(c.interface) 2>/dev/null || true
                COUNT=0
                while true; do
                  if /sbin/route -n get \(c.peerIP) >/dev/null 2>&1; then
                    /sbin/route change \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
                  else
                    /sbin/route add \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
                  fi
                  sleep 0.2; COUNT=$((COUNT+1))
                  if [ $COUNT -gt 10 ]; then break; fi
                done
                echo "[TB] READY \(c.interface)"
                """ }.joined(separator: "\n")

                return (peerID, connection, script)
            }

        let peersNeedingConfig = Set(peerConfigs.keys)

        // Run leader script and peer scripts concurrently — all osascript popups appear at the same time
        await withTaskGroup(of: Void.self) { group in

            group.addTask {
                try? await ThunderboltPreflight.shared.runAdminScript(leaderScript)
                
//                guard let proxy = await self.makeHelperProxy(errorHandler: { error in
//                    print("[XPC] Could not reach helper:", error)
//                }) else {
//                    print("[XPC] Failed to cast proxy — interface mismatch?")
//                    return
//                }
//                let result: String = await withCheckedContinuation { continuation in
//                    proxy.runCommand(cmd: leaderScript) { output in
//                        continuation.resume(returning: output)
//                    }
//                }
//                print("[XPC] Command output:", result)
                
                
                await MainActor.run {
                    for config in leaderConfigs {
                        if let idx = self.connectedPeers.firstIndex(where: { $0.connection == nil }) {
                            self.connectedPeers[idx].info["ip_addresses"] = [config.ip]
                        }
                        if let index = GraphState.shared.graph?.nodes.firstIndex(where: { $0.hostUUID == self.nodeID }) {
                            GraphState.shared.graph?.nodes[index].ip = config.ip
                        }
                    }
                }
            }

            // Wait for each peer to confirm TB configuration
            for peerID in peersNeedingConfig {
                group.addTask {
                    let ip: String = await withCheckedContinuation { continuation in
                        DispatchQueue.main.async {
                            self.pendingTBConfirmations[peerID] = continuation
                        }
                    }
                    print("[ClusterLeader] TB confirmed for", peerID, "ip:", ip)
                }
            }

            // Send peer scripts (their osascript popups fire here, same moment as leader's above)
            for entry in scriptsToSend {
                sendJSON(["type": "configureThunderbolt", "script": entry.script], over: entry.connection)
            }
        }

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

        print("[ClusterLeader] configureThunderbolt complete")
    }
    
    func launchCluster(folderURL: URL, entryPointURL: URL, profile: MemoryProfile) async {

        try? await Task.sleep(for: .seconds(1))

        // Ensure we have a valid topology graph (built from TB discovery)
        guard let graph = GraphState.shared.graph else {
            print("[ClusterLeader] Graph unavailable")
            return
        }

        // Must have at least one node to launch
        guard graph.nodes.count >= 1 else {
            print("[ClusterLeader] No nodes in graph — cannot launch")
            return
        }

        // Check if this is just a single-node run (no networking needed)
        let isSingleNode = graph.nodes.count == 1
        if isSingleNode {
            print("[ClusterLeader] Single-node mode — launching locally")
        }

        // Load the Python (or MLX) entry script from disk
        guard
            let scriptString = try? String(contentsOf: entryPointURL),
            let scriptData = scriptString.data(using: .utf8)
        else {
            print("[ClusterLeader] Failed to read entry point file from selected folder")
            return
        }

        // Unique ID for this distributed job
        let jobID = UUID().uuidString

        // Build job configuration (script + assets)
        let jobConfig = JobConfig(
            jobID: jobID,
            scriptBase64: scriptData.base64EncodedString(),
            scriptRelativePath: entryPointURL.path.replacingOccurrences(of: folderURL.path + "/", with: ""),
            arguments: [],
            environment: [:],
            assets: (try? collectAssets(from: folderURL)) ?? [],
            performanceProfile: profile.rawValue
        )

        // Use graph nodes as our execution order (ring topology)
        let ringNodes = graph.nodes

        // Determine rank offset so the launching device (this node) is rank 0.
        // ringNodes stays in original order
        let ringN = ringNodes.count
        let ringStartIdx = ringNodes.firstIndex(where: { $0.hostUUID == self.nodeID }) ?? 0

        // Build list of peers with rank assignments
        var peersList: [PeerInfo] = []

        for (i, node) in ringNodes.enumerated() {
            let rank = (i - ringStartIdx + ringN) % ringN
            peersList.append(
                PeerInfo(
                    nodeID: node.hostUUID,
                    hostname: node.name,
                    ipAddresses: node.ip.isEmpty ? [] : [node.ip],
                    rank: rank
                )
            )
        }

        // Multi-node Thunderbolt Configuration

        if !isSingleNode {

            // Leader interface configs (for this machine)
            var leaderConfigs: [(interface: String, ip: String, peerIP: String)] = []

            // Peer interface configs (per remote node)
            var peerConfigs: [String: [(interface: String, ip: String, peerIP: String)]] = [:]

            // Prevent configuring same interface twice
            var configuredLeaderInterfaces = Set<String>()

            // Walk all edges in topology graph
            for edge in graph.edges {
                let nodeA = ringNodes[edge.from]
                let nodeB = ringNodes[edge.to]
                let edgeKey = "\(nodeA.hostUUID)-\(nodeB.hostUUID)"

                // Leader-side assignments

                // If this node is nodeA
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

                // Same logic if this node is nodeB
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

                // Peer-side assignments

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

            // Gather peer IPs (to preserve control-plane routes)
            let peerIPs = connectedPeers.compactMap { ($0.info["ip_addresses"] as? [String])?.first }.joined(separator: " ")

            // Remove interfaces from bridge0
            let leaderBridgeCleanup = leaderConfigs.map { "  /sbin/ifconfig bridge0 deletem \($0.interface) 2>/dev/null || true" }.joined(separator: "\n")

            // Build one big shell script to run as root on the leader
            let leaderScript =
            """
            # Flush all stale 192.168 routes except peer control connections
            PEER_IPS="\(peerIPs)"
            for route in $(netstat -rn | grep '192\\.168' | awk '{print $1}'); do
              SKIP=0
              for peer_ip in $PEER_IPS; do
                if [ "$route" = "$peer_ip" ]; then
                  SKIP=1
                  break
                fi
              done
              if [ $SKIP -eq 1 ]; then
                echo "[TB] Preserving control connection route $route"
                continue
              fi
              /sbin/route delete $route 2>/dev/null || true
            done

            \(leaderBridgeCleanup)
            /sbin/ifconfig bridge0 destroy 2>/dev/null || true
            sleep 0.5
            echo "[TB] bridge0 destroyed"
            """
            +
            leaderConfigs.map { c in
            """

            echo "[TB] Configuring \(c.interface) -> \(c.ip) (peer \(c.peerIP))"

            /sbin/ifconfig \(c.interface) -alias 2>/dev/null || true
            /sbin/ifconfig \(c.interface) inet \(c.ip) netmask 255.255.255.252

            COUNT=0
            while ! /sbin/ifconfig \(c.interface) | grep -q "status: active"; do
              sleep 0.2
              COUNT=$((COUNT+1))
              if [ $COUNT -gt 25 ]; then
                echo "[TB] WARNING: interface \(c.interface) not ACTIVE"
                break
              fi
            done

            /sbin/route add -net 192.168.0.0/30 -interface \(c.interface) 2>/dev/null || true

            COUNT=0
            while true; do
              if /sbin/route -n get \(c.peerIP) >/dev/null 2>&1; then
                echo "[TB] route exists → change"
                /sbin/route change \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
              else
                echo "[TB] route missing → add"
                /sbin/route add \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
              fi

              sleep 0.2
              COUNT=$((COUNT+1))
              if [ $COUNT -gt 10 ]; then
                echo "[TB] WARNING: route setup failed for \(c.peerIP)"
                break
              fi
            done

            echo "[TB] FINAL STATE \(c.interface):"
            /sbin/ifconfig \(c.interface)
            /sbin/route -n get \(c.peerIP) 2>/dev/null || echo "[TB] route lookup failed"
            netstat -rn | grep 192\\.168

            echo "[TB] READY \(c.interface)"
            """
            }.joined(separator: "\n")

            
            let scriptsToSend: [(peerID: String, connection: NWConnection, script: String)] =
                peerConfigs.compactMap { peerID, configs in
                    guard let connection = connectedPeers.first(where: {
                        $0.info["node_id"] as? String == peerID
                    })?.connection else { return nil }

                    let peerControlIP = (connectedPeers.first(where: {
                        $0.info["node_id"] as? String == peerID
                    })?.info["ip_addresses"] as? [String])?.first ?? ""

                    let bridgeCleanup = configs.map { "  /sbin/ifconfig bridge0 deletem \($0.interface) 2>/dev/null || true" }.joined(separator: "\n")

                    let script =
                    """
                    # Flush all stale 192.168 routes except control connection
                    CONTROL_IP="\(peerControlIP)"
                    for route in $(netstat -rn | grep '192\\.168' | awk '{print $1}'); do
                      if [ "$route" = "$CONTROL_IP" ]; then
                        echo "[TB] Preserving control connection route $route"
                        continue
                      fi
                      /sbin/route delete $route 2>/dev/null || true
                    done

                    \(bridgeCleanup)
                    /sbin/ifconfig bridge0 destroy 2>/dev/null || true
                    sleep 0.5
                    echo "[TB] bridge0 destroyed"
                    """
                    +
                    configs.map { c in
                    """

                    echo "[TB] Configuring \(c.interface) -> \(c.ip) (peer \(c.peerIP))"

                    /sbin/ifconfig \(c.interface) -alias 2>/dev/null || true
                    /sbin/ifconfig \(c.interface) inet \(c.ip) netmask 255.255.255.252

                    COUNT=0
                    while ! /sbin/ifconfig \(c.interface) | grep -q "status: active"; do
                      sleep 0.2
                      COUNT=$((COUNT+1))
                      if [ $COUNT -gt 25 ]; then
                        echo "[TB] WARNING: interface \(c.interface) not ACTIVE"
                        break
                      fi
                    done

                    /sbin/route add -net 192.168.0.0/30 -interface \(c.interface) 2>/dev/null || true

                    COUNT=0
                    while true; do
                      if /sbin/route -n get \(c.peerIP) >/dev/null 2>&1; then
                        echo "[TB] route exists → change"
                        /sbin/route change \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
                      else
                        echo "[TB] route missing → add"
                        /sbin/route add \(c.peerIP) -interface \(c.interface) 2>/dev/null && break
                      fi

                      sleep 0.2
                      COUNT=$((COUNT+1))
                      if [ $COUNT -gt 10 ]; then
                        echo "[TB] WARNING: route setup failed for \(c.peerIP)"
                        break
                      fi
                    done

                    echo "[TB] FINAL STATE \(c.interface):"
                    /sbin/ifconfig \(c.interface)
                    /sbin/route -n get \(c.peerIP) 2>/dev/null || echo "[TB] route lookup failed"
                    netstat -rn | grep 192\\.168

                    echo "[TB] READY \(c.interface)"
                    """
                    }.joined(separator: "\n")

                    return (peerID, connection, script)
                }

            let peersNeedingConfig = Set(peerConfigs.keys)
            print("[ClusterLeader] Waiting for TB confirmation from \(peersNeedingConfig.count) peer(s)...")

            // Run leader script and peer scripts concurrently — all osascript popups appear at the same time
            await withTaskGroup(of: Void.self) { group in

                group.addTask {
                    try? await ThunderboltPreflight.shared.runAdminScript(leaderScript)
                    
//                    guard let proxy = await self.makeHelperProxy(errorHandler: { error in
//                        print("[XPC] Could not reach helper:", error)
//                    }) else {
//                        print("[XPC] Failed to cast proxy — interface mismatch?")
//                        return
//                    }
//                    let result: String = await withCheckedContinuation { continuation in
//                        proxy.runCommand(cmd: leaderScript) { output in
//                            continuation.resume(returning: output)
//                        }
//                    }
//                    print("[XPC] Command output:", result)
                    
                    
                    await MainActor.run {
                        for config in leaderConfigs {
                            if let idx = self.connectedPeers.firstIndex(where: { $0.connection == nil }) {
                                self.connectedPeers[idx].info["ip_addresses"] = [config.ip]
                            }
                            if let index = GraphState.shared.graph?.nodes.firstIndex(where: { $0.hostUUID == self.nodeID }) {
                                GraphState.shared.graph?.nodes[index].ip = config.ip
                            }
                        }
                    }
                }

                // Wait for each peer to confirm TB configuration
                for peerID in peersNeedingConfig {
                    group.addTask {
                        let ip: String = await withCheckedContinuation { continuation in
                            DispatchQueue.main.async {
                                self.pendingTBConfirmations[peerID] = continuation
                            }
                        }
                        print("[ClusterLeader] TB confirmed for", peerID, "ip:", ip)
                    }
                }

                // Send peer scripts (their osascript popups fire here, same moment as leader's above)
                for entry in scriptsToSend {
                    print("[ClusterLeader] Sending configureThunderbolt to", entry.peerID)
                    sendJSON([
                        "type": "configureThunderbolt",
                        "script": entry.script
                    ], over: entry.connection)
                }
            }

            print("[ClusterLeader] All peers confirmed TB configuration — proceeding to launch")
            thunderboltConfigured = true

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

            for i in peersList.indices {
                let nodeID = peersList[i].nodeID
                if let ips = connectedPeers.first(where: {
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
        } // end if !isSingleNode

        print("[\(ts())] [Launch] Building cluster config")

        let clusterConfig = ClusterConfig(
            worldSize: peersList.count,
            masterAddr: peersList.first?.ipAddresses.first ?? "127.0.0.1",
            masterPort: 32323
        )

        print("[\(ts())] [Launch] Cluster config built — worldSize=\(peersList.count) masterAddr=\(clusterConfig.masterAddr)")

        for peer in peersList {
            print("[\(ts())] [Launch] Processing peer \(peer.hostname) rank=\(peer.rank) nodeID=\(peer.nodeID)")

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

            print("[\(ts())] [Launch] Launch message built for \(peer.hostname)")

            if peer.nodeID == self.nodeID {
                print("[\(ts())] [Launch] This is me — launching locally")
                do {
                    print("[\(ts())] [Launch] Calling jobRunner.start()")
                    try RuntimeManager.shared.launch(launchMessage, profile: profile)
                    print("[\(ts())] [Launch] jobRunner.start() returned — Terminal should be open")
                } catch {
                    print("[\(ts())] [Launch] Local launch failed:", error)
                }
            } else {
                print("[\(ts())] [Launch] Looking up connection for \(peer.hostname)")
                if let connection = connectedPeers.first(where: {
                    $0.info["node_id"] as? String == peer.nodeID
                })?.connection {
                    print("[\(ts())] [Launch] Connection found for \(peer.hostname) — serializing message")
                    do {
                        let data = try JSONEncoder().encode(launchMessage)
                        print("[\(ts())] [Launch] Message serialized — \(data.count) bytes — sending")
                        sendRawData(data, over: connection)
                        print("[\(ts())] [Launch] Message sent to \(peer.hostname)")
                    } catch {
                        print("[\(ts())] [Launch] Failed to serialize launch message:", error)
                    }
                } else {
                    print("[\(ts())] [Launch] NO CONNECTION FOUND for \(peer.hostname) nodeID=\(peer.nodeID)")
                    print("[\(ts())] [Launch] connectedPeers:", connectedPeers.map {
                        ($0.info["node_id"] as? String ?? "?", $0.info["hostname"] as? String ?? "?")
                    })
                }
            }

            print("[\(ts())] [Launch] Done processing \(peer.hostname)")
        }

        print("[\(ts())] [Launch] All peers processed")

        // Cache config for fast relaunch
        lastLaunchConfig = LastLaunchConfig(
            peersList: peersList,
            clusterConfig: clusterConfig,
            folderURL: folderURL,
            entryPointURL: entryPointURL,
            profile: profile
        )

        folderURL.stopAccessingSecurityScopedResource()
        print("[\(ts())] [ClusterLeader] Distributed launch complete.")
        print("[ClusterLeader] Distributed launch complete.")
    } // end launchCluster

    
    var canRelaunch: Bool { lastLaunchConfig != nil }

    func relaunchCluster(folderURL: URL? = nil, entryPointURL: URL? = nil, profile: MemoryProfile? = nil) async {
        guard let cached = lastLaunchConfig else {
            print("[ClusterLeader] relaunchCluster() called but no cached config — use launchCluster() first")
            return
        }

        let effectiveFolderURL     = folderURL     ?? cached.folderURL
        let effectiveEntryPointURL = entryPointURL ?? cached.entryPointURL
        let effectiveProfile = profile ?? cached.profile

        // Re-acquire security-scoped access if needed (best-effort; no-op if already open).
        _ = effectiveFolderURL.startAccessingSecurityScopedResource()
        defer { effectiveFolderURL.stopAccessingSecurityScopedResource() }

        guard
            let scriptString = try? String(contentsOf: effectiveEntryPointURL),
            let scriptData   = scriptString.data(using: .utf8)
        else {
            print("[ClusterLeader] relaunchCluster: failed to read entry point")
            ErrorState.shared.reportError("Could not read script file for re-launch.")
            return
        }

        let jobID = UUID().uuidString
        print("[\(ts())] [Relaunch] New job ID: \(jobID)")

        let jobConfig = JobConfig(
            jobID: jobID,
            scriptBase64: scriptData.base64EncodedString(),
            scriptRelativePath: effectiveEntryPointURL.path
                .replacingOccurrences(of: effectiveFolderURL.path + "/", with: ""),
            arguments: [],
            environment: [:],
            assets: (try? collectAssets(from: effectiveFolderURL)) ?? [],
            performanceProfile: effectiveProfile.rawValue
        )

        let peersList      = cached.peersList
        let clusterConfig  = cached.clusterConfig

        for peer in peersList {
            print("[\(ts())] [Relaunch] Dispatching to \(peer.hostname) rank=\(peer.rank)")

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

            if peer.nodeID == self.nodeID {
                print("[\(ts())] [Relaunch] Launching locally")
                do {
                    try RuntimeManager.shared.launch(launchMessage, profile: effectiveProfile)
                } catch {
                    print("[\(ts())] [Relaunch] Local launch failed:", error)
                    ErrorState.shared.reportError("Local re-launch failed: \(error.localizedDescription)")
                }
            } else {
                if let connection = connectedPeers.first(where: {
                    $0.info["node_id"] as? String == peer.nodeID
                })?.connection {
                    do {
                        let data = try JSONEncoder().encode(launchMessage)
                        sendRawData(data, over: connection)
                        print("[\(ts())] [Relaunch] Sent to \(peer.hostname)")
                    } catch {
                        print("[\(ts())] [Relaunch] Serialize failed for \(peer.hostname):", error)
                    }
                } else {
                    print("[\(ts())] [Relaunch] No connection for \(peer.hostname) — skipping")
                    ErrorState.shared.reportError("Lost connection to \(peer.hostname). Try a full re-launch.")
                }
            }
        }

        // Update the cache with possibly-new folder / entry point URLs.
        lastLaunchConfig = LastLaunchConfig(
            peersList: peersList,
            clusterConfig: clusterConfig,
            folderURL: effectiveFolderURL,
            entryPointURL: effectiveEntryPointURL,
            profile: effectiveProfile
        )

        print("[\(ts())] [ClusterLeader] Re-launch complete.")
    }
    
    // MARK: - Job Preparation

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
    
    // MARK: - Topology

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
    // MARK: Interpreter
    
    func setPythonEnvironment(_ pythonEnv: PythonEnvironment) {
        self.pythonEnvironment = pythonEnv
    }
    
    // MARK: Broadcasting View Change
    
    func setNavigationManager(_ manager: NavigationManager) {
        self.navigationManager = manager
    }
    
    func broadcastViewChange(to view: NavigationManager.ViewType, pressedBy pressedNodeID: String) {
        let message: [String: Any] = [
            "type": "view_change",
            "view": view.rawValue,
            "continue_pressed_by": pressedNodeID,
            "timestamp": Date().timeIntervalSince1970
        ]
        
        print("[ClusterLeader] Broadcasting view change to: \(view.rawValue) pressed by: \(pressedNodeID)")
        
        if pressedNodeID != self.nodeID {
            navigationManager?.navigateTo(view)
        }
        
        for (connection, _) in connectedPeers {
            guard let connection else { continue }
            sendJSON(message, over: connection)
        }
    }
    
    func leaderViewChanged(to view: NavigationManager.ViewType) {
        let pressedID = nodeID
        
        // Update who pressed continue
        DispatchQueue.main.async {
            ClusterState.shared.continuePressedByNode = pressedID
        }
        
        // Update leader navigation manager
        navigationManager?.navigateTo(view)
        
        if view == .graph {
            sendGraphToPeers()
        }

        broadcastViewChange(to: view, pressedBy: pressedID)
    }
    
    func sendGraphToPeers() {
        guard let graph = GraphState.shared.graph else {
            print("[ClusterLeader] Cannot send graph - graph is nil")
            return
        }
        
        do {
            let data = try JSONEncoder().encode(graph)
            let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            
            var message = json
            message["type"] = "graph_update"
            
            print("[ClusterLeader] Sending graph_update to \(connectedPeers.count) peers")
            print("[ClusterLeader] Graph has \(graph.nodes.count) nodes and \(graph.edges.count) edges")
            
            for (connection, _) in connectedPeers {
                if let connection {
                    sendJSON(message, over: connection)
                }
            }
        } catch {
            print("[ClusterLeader] Failed to send graph_update: \(error)")
        }
    }



} // end ClusterLeader
