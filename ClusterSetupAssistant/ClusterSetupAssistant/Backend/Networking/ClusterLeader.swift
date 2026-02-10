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
                self.printDeviceInfo(json)

                sendJSON([
                    "type": "ack",
                    "cluster_size": self.connectedPeers.count
                ], over: connection)

                self.broadcastClusterState()

                if let tbConnections = json["tbConnections"] as? String {
                    if let ifaceMap = json["ifaceMap"] as? String {
                        self.devices.devices.append(.init(name: "This Mac", image: "mac-studio-2025", tbConnections: tbConnections, ifaceMap: ifaceMap))
                    }}
            case "peer_ready":
                if let id = json["node_id"] as? String {
                    print("Peer ready:", id)
                    self.readyPeers.insert(id)
                    self.maybeBroadcastGraph()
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


    // Print device information
    private func printDeviceInfo(_ json: [String: Any]) {
        print("\n Device Connected:")
        print("  Node ID: \(json["node_id"] ?? "unknown")")
        print("  Hostname: \(json["hostname"] ?? "unknown")")
        
        if let deviceName = json["device_name"] as? String {
            print("  Device Name: \(deviceName)")
        }
        
        if let deviceModel = json["device_model"] as? String {
            print("  Device Model: \(deviceModel)")
        }
        
        if let systemName = json["system_name"] as? String {
            print("  System Name: \(systemName)")
        }
        
        if let systemVersion = json["system_version"] as? String {
            print("  System Version: \(systemVersion)")
        }
        
        if let osVersion = json["os_version"] as? String {
            print("  OS Version: \(osVersion)")
        }
        
        if let memory = json["physical_memory"] as? UInt64 {
            let memoryGB = Double(memory) / 1_073_741_824.0
            print("  Physical Memory: \(String(format: "%.2f", memoryGB)) GB")
        }
        
        if let ipAddresses = json["ip_addresses"] as? [String], !ipAddresses.isEmpty {
            print("  IP Addresses: \(ipAddresses.joined(separator: ", "))")
        }
        
        print("\n Total devices in cluster: \(connectedPeers.count)\n")
    }
    
    private func registerSelf() {
        let processInfo = ProcessInfo.processInfo


        let selfInfo: [String: Any] = [
            "node_id": nodeID,
            "hostname": Host.current().localizedName ?? "Leader",
            "os_version": processInfo.operatingSystemVersionString,
            "physical_memory": processInfo.physicalMemory,
            "chip_name": SystemInfo.chipName,
            "ip_addresses": [],
            "role": "leader",
            "is_self": true

        ]

        connectedPeers.append((connection: nil, info: selfInfo))
    }


    // Get current cluster status
    func getClusterStatus() -> [String: Any] {
        return [
            "total_peers": connectedPeers.count,
            "peers": connectedPeers
        ]
    }
    
    private func buildAndBroadcastGraph() {
        let peers = connectedPeers.map { $0.info }

        let hosts = TCPGraphAdapter.makeHostInfos(from: peers)
//        let tbHosts = TCPGraphAdapter.makeStubTBHosts(from: hosts)
        let tbHosts = TCPGraphAdapter.makeTBHosts(from: hosts, peers: peers)

        // prnting tbhosts and ports for debug
        #if DEBUG
        print("TB HOSTS (leader)")
        for h in tbHosts {
            print("hostUUID:", h.hostUUID, "ports:", h.ports.count)
            for p in h.ports {
                print("  -", p.interface, p.portUUID, "->", p.connectedToUUID ?? "nil")
            }
        }
        #endif

        do {
            let graph = try FinalGraph.buildGraph(nodes: hosts, tbHosts: tbHosts)

            let graphJSON: [String: Any] = GraphExport.toDict(graph)
                .merging(["type": "graph_update"]) { $1 }

            for (connection, _) in connectedPeers {
                guard let connection else { continue }
                sendJSON(graphJSON, over: connection)
            }

            GraphDecoder.decodeAndApply(graphJSON)

        } catch {
            print("Graph build failed:", error)
            GraphState.shared.fail(error)
        }
    }
    
    
    
    private func maybeBroadcastGraph() {
        let expectedPeers = connectedPeers
            .filter { $0.info["role"] as? String != "leader" }
            .compactMap { $0.info["node_id"] as? String }

        guard readyPeers.count >= expectedPeers.count else {
            print("Waiting for peers to be ready")
            return
        }

        print("All peers ready — building graph")
        buildAndBroadcastGraph()
    }
    
    func createIP() {
        var thunderbolt_connections: [ThunderboltRoot] = []
        var interface_maps: [[String : String]] = [[:]]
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

        print(thunderbolt_connections)
        let (tb_hosts, uuid_reverse_index) = extract_connectivity(thunderbolt_connections: thunderbolt_connections, interface_maps: interface_maps)

        let ips = IPConfigurator(hosts: hosts, tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)
        
        print(tb_hosts)
        
        
        
//        let connectivity = make_connectivity_matrix(tb_hosts: tb_hosts, uuid_reverse_index: uuid_reverse_index)
//        let rings = extract_rings(connectivity: connectivity)
//        print(rings)
//        if rings.count > 0 {
//            configure_ring(hosts: hosts, ips: ips, ring: rings[0])
//        }
    }
}

