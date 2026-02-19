//
//  ClusterLeader.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Network
import Foundation

final class ClusterLeader {
    
    private let nodeID: String

    // TCP server listening for connections.
    private let listener: NWListener
    
    // Store connection and peer info
    private var connectedPeers: [(connection: NWConnection?, info: [String: Any])] = []
    
    var name: String = ""
    var devices: Devices

    // Wait for peers
    private var readyPeers = Set<String>()

    //Constructor (defaults to port 5555).
    init(nodeID: String, listener: NWListener, devices: Devices) {
        self.nodeID = nodeID
        self.listener = listener
        self.devices = devices
    }
       
    //Listens for new connections.
    func start() {
        
        //Output state info to user.
        registerSelf()
        broadcastClusterState()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                print("ClusterLeader listening")
            case .failed(let error):
                print("Leader failed:", error)
            default:
                break
            }
        }
        
        // Handler for when new peer connects.
        listener.newConnectionHandler = { connection in
            print("Incoming peer connection")
            connection.start(queue: .main)
            self.handleConnection(connection)
        }
        //Start listener.
        listener.start(queue: .main)
    }

    private func handleConnection(_ connection: NWConnection) {
        receiveJSON(from: connection) { json in
            guard let type = json["type"] as? String else { return }

            switch type {
            case "hello":
                guard let id = json["node_id"] as? String else { return }
                
                // confirm tb_ports arrived
                if let tbPorts = json["tb_ports"] as? [[String: Any]] {
                    print("Leader received hello tb_ports =", tbPorts.count)
                } else {
                    print("Leader received hello with NO tb_ports")
                }

                guard !self.connectedPeers.contains(where: {
                    $0.info["node_id"] as? String == id
                }) else {
                    print("Duplicate peer ignored:", id)
                    return
                }

                var deviceInfo = json
                deviceInfo.removeValue(forKey: "type")

                self.connectedPeers.append((connection: connection, info: deviceInfo))
//                self.printDeviceInfo(json)

                sendJSON([
                    "type": "ack",
                    "cluster_size": self.connectedPeers.count
                ], over: connection)

                self.broadcastClusterState()

                if let tbConnections = json["tbConnections"] as? String {
                    if let ifaceMap = json["ifaceMap"] as? String {
                        self.devices.addDevice(DeviceInfo(tbConnections: tbConnections, ifaceMap: ifaceMap, deviceName: SystemInfo.deviceName, modelName: SystemInfo.modelName, hostname: SystemInfo.hostName, chipName: SystemInfo.chipName, unifiedMemory: SystemInfo.unifiedMemory))
                    }}
            case "peer_ready":
                if let id = json["node_id"] as? String {
                    print("Peer ready:", id)
                    self.readyPeers.insert(id)
//                    self.maybeBroadcastGraph()
                }

            default:
                print("Unknown message:", json)
            }

        }
    }

    
    // Broadcast cluster state to all connected peers
        private func broadcastClusterState() {
            let clusterData: [String: Any] = [
                "type": "cluster_update",
                "total_peers": connectedPeers.count,
                "peers": connectedPeers.map { $0.info }
            ]
            
            print("\nBroadcasting cluster state to \(connectedPeers.count) peers")
            
            for (connection, _) in connectedPeers {
                guard let connection = connection else { continue }
                sendJSON(clusterData, over: connection)
            }

            ClusterState.shared.update(from: clusterData)

        }
    
    private func registerSelf() {
        let selfIPs = getLocalIPAddresses()

        let selfInfo: [String: Any] = [
            "node_id": nodeID,
            "device_name": SystemInfo.deviceName,
            "model_name": SystemInfo.modelName,
            "hostname": SystemInfo.hostName,
            "chip_name": SystemInfo.chipName,
            "unified_memory": SystemInfo.unifiedMemory,
            "operating_system": SystemInfo.operatingSystem,
            "ip_addresses": selfIPs,
            "tbConnections": extract_tb_data(),
            "ifaceMap": extract_interface(),
            "role": "leader",
            "is_self": true
        ]


        connectedPeers.append((connection: nil, info: selfInfo))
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
                  interface.ifa_addr.pointee.sa_family == UInt8(AF_INET)
            else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))

            getnameinfo(
                interface.ifa_addr,
                socklen_t(interface.ifa_addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )

            addresses.append(String(cString: hostname))
        }

        return addresses
    }



    // Get current cluster status
    func getClusterStatus() -> [String: Any] {
        return [
            "total_peers": connectedPeers.count,
            "peers": connectedPeers
        ]
    }
    
//
//    private func buildAndBroadcastGraph() {
//        let peers = connectedPeers.map { $0.info }
//
//        let hosts = TCPGraphAdapter.makeHostInfos(from: peers)
////        let tbHosts = TCPGraphAdapter.makeStubTBHosts(from: hosts)
//        let tbHosts = TCPGraphAdapter.makeTBHosts(from: hosts, peers: peers)
//
//        // prnting tbhosts and ports for debug
//        #if DEBUG
//        print("TB HOSTS (leader)")
//        for h in tbHosts {
//            print("hostUUID:", h.hostUUID, "ports:", h.ports.count)
//            for p in h.ports {
//                print("  -", p.interface, p.portUUID, "->", p.connectedToUUID ?? "nil")
//            }
//        }
//        #endif
//
//        do {
//            let graph = try FinalGraph.buildGraph(nodes: hosts, tbHosts: tbHosts)
//
//            let graphJSON: [String: Any] = GraphExport.toDict(graph)
//                .merging(["type": "graph_update"]) { $1 }
//
//            for (connection, _) in connectedPeers {
//                guard let connection else { continue }
//                sendJSON(graphJSON, over: connection)
//            }
//
//            GraphDecoder.decodeAndApply(graphJSON)
//
//        } catch {
//            print("Graph build failed:", error)
//            GraphState.shared.fail(error)
//        }
//    }
        
        private func getLeaderIP() -> String {
            if connectedPeers.count == 1 {
                // Single-node cluster
                return "127.0.0.1"
            }

            // Otherwise attempt real IP discovery
            if let ip = discoverActualIP() {
                return ip
            }

            print("Warning: Leader IP not available, defaulting to localhost")
            return "127.0.0.1"
        }
    
    
    private func discoverActualIP() -> String? {
        var address: String?

        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr = ifaddr

        while ptr != nil {
            defer { ptr = ptr?.pointee.ifa_next }

            guard let interface = ptr?.pointee else { continue }
            let addrFamily = interface.ifa_addr.pointee.sa_family

            if addrFamily == UInt8(AF_INET) {

                let name = String(cString: interface.ifa_name)

                if name == "lo0" { continue }

                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))

                getnameinfo(
                    interface.ifa_addr,
                    socklen_t(interface.ifa_addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    socklen_t(0),
                    NI_NUMERICHOST
                )

                let ip = String(cString: hostname)
                
                //thunderbolt first priority
                if ip.hasPrefix("169.254.") {
                    return ip
                }

                // Save non-loopback as fallback
                if address == nil {
                    address = ip
                }
            }
        }

        return address
    }

        
        private func sendRawData(_ data: Data, over connection: NWConnection) {
            var length = UInt32(data.count).bigEndian
            let header = Data(bytes: &length, count: 4)

            connection.send(
                content: header + data,
                completion: .contentProcessed { error in
                    if let error = error {
                        print("Send error:", error)
                    }
                }
            )
        }

    private func sendLaunchMessage(
        _ message: MLXLaunchMessage,
        over connection: NWConnection?
    ) {
        do {
            let data = try JSONEncoder().encode(message)

            if let connection = connection {
                sendRawData(data, over: connection)
            } else {
                // Leader = rank 0
                print("Leader launching locally with rank \(message.node.rank)")
                try RuntimeManager.shared.launch(message)
            }

        } catch {
            print("Failed to launch:", error)
        }
    }

    
    func launchCluster(scriptURL: URL) {

        do {
            try RuntimeManager.shared.ensureEnvironment()
        } catch {
            print("Runtime setup failed:", error)
            return
        }

        print("Launching distributed MLX job...")

        let jobID = UUID().uuidString

        // Read script
        let originalScript: String
        do {
            originalScript = try String(contentsOf: scriptURL, encoding: .utf8)
        } catch {
            print("Failed to read script file:", error)
            return
        }

        guard let scriptData = originalScript.data(using: .utf8) else {
            print("Failed to encode script")
            return
        }

        let scriptBase64 = scriptData.base64EncodedString()

        let scriptFolder = scriptURL.deletingLastPathComponent()

        let assets: [AssetFile]
        do {
            assets = try collectAssets(from: scriptFolder)
            print("Collected \(assets.count) assets")
        } catch {
            print("Failed collecting assets:", error)
            return
        }

        let jobConfig = JobConfig(
            jobID: jobID,
            scriptBase64: scriptBase64,
            scriptName: scriptURL.lastPathComponent,
            arguments: [],
            environment: [:],
            assets: assets
        )


        // Deterministic ordering
        let sortedPeers = connectedPeers.sorted {
            ($0.info["node_id"] as? String ?? "") <
            ($1.info["node_id"] as? String ?? "")
        }

        // Assign ranks
        let peersList: [PeerInfo] = sortedPeers.enumerated().compactMap { (index, peer) -> PeerInfo? in

            guard
                let nodeID = peer.info["node_id"] as? String,
                let hostname = peer.info["hostname"] as? String,
                let ips = peer.info["ip_addresses"] as? [String]
            else {
                return nil
            }

            return PeerInfo(
                nodeID: nodeID,
                hostname: hostname,
                ipAddresses: ips,
                rank: index
            )
        }

        let worldSize = peersList.count

        let clusterConfig = ClusterConfig(
            worldSize: worldSize,
            masterAddr: getLeaderIP(),
            masterPort: 32323   // fixed for ring
        )

        for peer in peersList {

            let nodeConfig = NodeConfig(
                rank: peer.rank,
                nodeID: peer.nodeID,
                hostname: peer.hostname
            )

            let launchMessage = MLXLaunchMessage(
                type: .launch,
                protocolVersion: 1,
                job: jobConfig,
                cluster: clusterConfig,
                node: nodeConfig,
                peers: peersList
            )

            if let tuple = connectedPeers.first(where: {
                $0.info["node_id"] as? String == peer.nodeID
            }) {
                sendLaunchMessage(launchMessage, over: tuple.connection)
            }

        }

        scriptURL.stopAccessingSecurityScopedResource()
    }
    
    private func collectAssets(from folder: URL) throws -> [AssetFile] {

        var assets: [AssetFile] = []

        let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: nil
        )!

        for case let fileURL as URL in enumerator {

            if fileURL.hasDirectoryPath { continue }

            let data = try Data(contentsOf: fileURL)
            let base64 = data.base64EncodedString()

            let relative = fileURL.path
                .replacingOccurrences(of: folder.path + "/", with: "")

            assets.append(
                AssetFile(
                    relativePath: relative,
                    base64Data: base64
                )
            )
        }

        return assets
    }



    
    func createIP() {
        var thunderbolt_connections: [ThunderboltRoot] = []
        var interface_maps: [[String : String]] = []
        var hosts: [Host_] = []
        
        let decoder = JSONDecoder()

        for (idx, device) in devices.devices.enumerated() {
            do {
                let root = try decoder.decode(ThunderboltRoot.self, from: Data(device.tbConnections.utf8))
                thunderbolt_connections.append(root)
            } catch {
                print(error)
                break
            }
            interface_maps.append(parse_hardware_ports(ports_string: device.ifaceMap))

            hosts.append(Host_(rank: idx, ssh_hostname: "\(idx)", ports: ["35.9.22.8\(idx)"]))
        }

        let (tb_hosts, uuid_reverse_index) = extract_connectivity(thunderbolt_connections: thunderbolt_connections, interface_maps: interface_maps)

        let ips = IPConfigurator(hosts: hosts, tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)
        
        print(tb_hosts)
        
        let connectivity = make_connectivity_matrix(tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)
        print(connectivity)
        let rings = extract_rings(connectivity: connectivity)
        print(rings)
        if rings.count > 0 {
            configure_ring(hosts: hosts, ips: ips, ring: rings[0])
        }
    }
}

