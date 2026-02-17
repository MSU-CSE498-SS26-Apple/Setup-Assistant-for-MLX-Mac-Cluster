//
//  ClusterPeer.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Foundation
import Network

final class ClusterPeer {
    
    private let connection: NWConnection
    private let nodeID: String
    private let hostname: String
    
    // MLX protocol decoder (peer)
    private let mlxDecoder = MLXMsgDecoder()
    private let mlxRunner = MLXJobRunner()
    
    var clusterData: [String: Any] = [:]
    
    // Constructor.
    init(connection: NWConnection, nodeID: String) {
        self.connection = connection
        self.nodeID = nodeID
        self.hostname = Host.current().localizedName ?? "unknown"
    }
    
    // Gather device info
    private func getDeviceInfo() -> [String: Any] {
        var info: [String: Any] = [
            "type": "hello",
            "node_id": self.nodeID,
            "hostname": self.hostname,
            "dedupe_key": self.hostname + "_" + String(ProcessInfo.processInfo.physicalMemory),
            "tbConnections": extract_tb_data(),
            "ifaceMap": extract_interface()
        ]
        
        // OS version and physical memory.
        let processInfo = ProcessInfo.processInfo
        info["os_version"] = processInfo.operatingSystemVersionString
        info["physical_memory"] = processInfo.physicalMemory
        
        // Chipname
        info["chip_name"] = SystemInfo.chipName
        
        // IP addresses.
        info["ip_addresses"] = getIPAddresses()
        
        return info
    }
    
    // get ip adr
    private func getIPAddresses() -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        // collect iffacename, ip
        var found: [(String, String)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = first

        while let interface = ptr?.pointee {
            ptr = interface.ifa_next

            let name = String(cString: interface.ifa_name)

            // skip bad candidates
            if name == "lo0" || name == "awdl0" || name == "llw0" { continue }
            if interface.ifa_addr.pointee.sa_family != UInt8(AF_INET) { continue }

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

            let ip = String(cString: hostname)
            found.append((name, ip))
        }

        // for scoring pick best first
        func score(iface: String, ip: String) -> Int {
            let isLinkLocal = ip.hasPrefix("169.254.")
            let isBridge = iface.hasPrefix("bridge")
            let isEn = iface.hasPrefix("en")
            let isWifi = (iface == "en0")

            if isLinkLocal && (isBridge || (isEn && !isWifi)) { return 100 }
            if isLinkLocal { return 80 }
            if (isBridge || (isEn && !isWifi)) { return 50 }
            return 10
        }

        let sorted = found.sorted {
            score(iface: $0.0, ip: $0.1) > score(iface: $1.0, ip: $1.1)
        }

        let ips = sorted.map { $0.1 }

        // Only return Thunderbolt link-local IP
        if let tbIP = ips.first(where: { $0.hasPrefix("169.254.") }) {
            return [tbIP]
        }

        // fallback if no Thunderbolt
        return Array(ips.prefix(1))

    }
    
  
    
    // start connecting to leader
    func start() {
        print("ClusterPeer starting")
        
        receiveJSON(from: connection) { json in
               self.handleMessage(json)
           }
           sendJSON(self.getDeviceInfo(), over: self.connection)
        
        connection.stateUpdateHandler = { state in
            print("Peer state:", state)

            if case .waiting(let error) = state {
                print("Waiting:", error)
            }

            if case .failed(let error) = state {
                print("Failed:", error)
            }
        }

    }
    
    func handleStateUpdate(state: NWConnection.State) {
        print("Peer state:", state)

        switch state {
        case .ready:
            print("Connected to ClusterLeader")

            receiveJSON(from: self.connection) { json in
                self.handleMessage(json)
            }

            sendJSON(self.getDeviceInfo(), over: self.connection)

        case .failed(let error):
            print("Peer failed:", error)

        default:
            break
        }
    }
    
    func handleMessage(_ json: [String: Any]) {
        print("[Peer] received type:", json["type"] ?? "nil")
        
        // Always extract type once
        guard let type = json["type"] as? String else { return }

        if type.hasPrefix("mlx_") {
            do {
                let decoded = try mlxDecoder.decode(from: json)
                
                switch decoded {
                case .launch(let launch):
                    handleMLXLaunch(launch)
                    
                case .stop(let stop):
                    handleMLXStop(stop)
                    
                case .status(let status):
                    handleMLXStatus(status)
                }
            } catch {
                print("MLX decode error:", error)
            }
            
            return
        }
        switch type {
            
        case "ack":
            print("Received ACK from leader")
            DispatchQueue.main.async {
               // ClusterState.shared.totalPeers += 1
            }
            sendPeerReady()
            
        case "cluster_update":
            print("Received cluster update")
            ClusterState.shared.update(from: json)
            
       // case "graph_update":
           // print("Received graph update")
           // GraphDecoder.decodeAndApply(json)
            
        default:
            print("Unknown message type:", type)
        }
    }

    
    private func printClusterUpdate() {
            guard let totalPeers = clusterData["total_peers"] as? Int,
                  let peers = clusterData["peers"] as? [[String: Any]] else {
                return
            }
            
            print("\n Cluster Update - \(totalPeers) devices in cluster\n")
            
            for (index, peer) in peers.enumerated() {
                print("Device \(index + 1): \(peer["hostname"] ?? "unknown")")
            }
            print("")
        
            print(clusterData)
        }
    
        private func sendPeerReady() {
            sendJSON([
                "type": "peer_ready",
                "node_id": nodeID
            ], over: self.connection)
        }
    
    
    // MLX handling
    private func handleMLXLaunch(_ msg: MLXLaunchMessage) {
        do {
            try RuntimeManager.shared.ensureEnvironment()
        } catch {
            print("Runtime setup failed on peer:", error)
            return
        }
        print("MLX launch received:",
              "jobID=\(msg.job.jobID)",
              "rank=\(msg.node.rank)",
              "worldSize=\(msg.cluster.worldSize)",
              "scriptBase64 length=\(msg.job.scriptBase64.count)")


        do {
            try mlxRunner.start(launch: msg)
        } catch {
            print("MLX job start failed:", error)
        }
    }

    private func handleMLXStop(_ msg: MLXStopMessage) {
        print("MLX stop received:", "jobID=\(msg.jobID)")
        mlxRunner.stop(jobID: msg.jobID)
    }

    private func handleMLXStatus(_ msg: MLXStatusMessage) {
        print("MLX status received:",
              "type=\(msg.type.rawValue)",
              "jobID=\(msg.jobID)",
              "nodeID=\(msg.nodeID)",
              "status=\(msg.status.rawValue)")
    }
}

