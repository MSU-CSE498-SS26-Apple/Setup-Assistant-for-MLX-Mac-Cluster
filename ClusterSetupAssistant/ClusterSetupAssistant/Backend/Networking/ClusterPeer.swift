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
    
    // Get IP addresses
    private func getIPAddresses() -> [String] {
        
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        
        // System call to get network info.
        guard getifaddrs(&ifaddr) == 0 else { return [] }
        // Clean up memory.
        defer { freeifaddrs(ifaddr) }
        
        var addresses: [String] = []
        var ptr = ifaddr
        
        //Loop through all interfaces found.
        while let interface = ptr?.pointee {
            ptr = interface.ifa_next
            
            let name = String(cString: interface.ifa_name)
            
            //Skip loopback interface
            guard name != "lo0",
                  interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
            
            addresses.append(String(cString: hostname))
        }
        
        return addresses
    }
    
//    func handleMessage(_ json: [String: Any]) {
//        guard let type = json["type"] as? String else { return }
//
//        switch type {
////        case "ack":
////            print("Received ACK from leader")
////            DispatchQueue.main.async {
////                ClusterState.shared.totalPeers += 1
////            }
////            sendPeerReady()
////
////        case "cluster_update":
////            print("Received cluster update")
////            ClusterState.shared.update(from: json)
//
//        case "graph_update":
//            print("Received graph update")
////            GraphDecoder.decodeAndApply(json)
//
//        default:
//            print("Unknown message type:", type)
//        }
//    }
    
    func handleMessage(_ json: [String: Any]) {
        print("[Peer] received type:", json["type"] ?? "nil")
        // try MLX protocol messages first
        if let type = json["type"] as? String,
           type.hasPrefix("mlx_") {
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

        // existing non-MLX messages
        guard let type = json["type"] as? String else { return }

        switch type {
        case "graph_update":
            print("Received graph update")
            // GraphDecoder.decodeAndApply(json)

        default:
            print("Unknown message type:", type)
        }
    }
    
    
    // start connecting to leader
    func start() {
        print("ClusterPeer starting")

        #if DEBUG
        // debugInjectFakeMLXLaunch()
        #endif
        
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
    
    
    
    // REMOVE LATER TEMPORARY TEST
    private func debugInjectFakeMLXLaunch() {
        let fake: [String: Any] = [
            "type": "mlx_launch",
            "protocolVersion": 1,
            "job": [
                "jobID": "job-123",
                "script": "-c",
                "arguments": [
                    "import time; print('hello from peer'); time.sleep(2); print('done from peer')"
                ],
                "environment": [:]
            ],
            "cluster": [
                "worldSize": 3,
                "masterAddr": "127.0.0.1",
                "masterPort": 29500
            ],
            "node": [
                "rank": 1,
                "nodeID": "peer-1",
                "hostname": "Jupiter"
            ]
        ]

        print("[TEST] injecting fake MLX launch")
        handleMessage(fake)
    }
    // REMOVE
    
    
    // MLX handling
    private func handleMLXLaunch(_ msg: MLXLaunchMessage) {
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
        // Usually peer->leader, but we decode anyway for symmetry / future use.
        print("MLX status received:",
              "type=\(msg.type.rawValue)",
              "jobID=\(msg.jobID)",
              "nodeID=\(msg.nodeID)",
              "status=\(msg.status.rawValue)")
    }
}

