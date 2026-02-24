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
    
    var clusterData: [String: Any] = [:]
    
    private var peerUpdateTimer: DispatchSourceTimer?
    
    // Constructor.
    init(connection: NWConnection, nodeID: String) {
        self.connection = connection
        self.nodeID = nodeID
    }
    
    // send updated TB + interface info to leader
    private func sendPeerUpdate() {
        let tb = extract_tb_data()
        
        // DELETE LATER
        var connected = -1
        if let data = tb.data(using: .utf8),
           let root = try? JSONDecoder().decode(ThunderboltRoot.self, from: data) {

            connected = root.SPThunderboltDataType
                .flatMap { $0._items ?? [] }
                .filter { !$0.domain_uuid_key.isEmpty }
                .count
        }
        print("[Peer] tb chars=\(tb.count) connectedItems=\(connected)")
        // DELETE LATER
        
        print("[Peer] sending peer_update tbConnections chars:", tb.count)
        
        let msg: [String: Any] = [
            "type": "peer_update",
            "node_id": self.nodeID,
            "tbConnections": extract_tb_data(),
            "ifaceMap": extract_interface(),
            "ip_addresses": getIPAddresses()
        ]

        sendJSON(msg, over: self.connection)
    }

    
    // Gather device info
    private func getDeviceInfo() -> [String: Any] {
        var info: [String: Any] = [
            "type": "hello",
            "node_id": self.nodeID,
            "dedupe_key": SystemInfo.hostName + "_" + String(ProcessInfo.processInfo.physicalMemory),
            "zz": "paulopau",
            
            "tbConnections": extract_tb_data(),
            "ifaceMap": extract_interface(),
            "device_name": SystemInfo.deviceName,
            "model_name": SystemInfo.modelName,
            "hostname": SystemInfo.hostName,
            "chip_name": SystemInfo.chipName,
            "unified_memory": SystemInfo.unifiedMemory,
            "ip_addresses": getIPAddresses(),
            "os_version": SystemInfo.operatingSystem
        ]
        
        // OS version and physical memory.
        let processInfo = ProcessInfo.processInfo
        info["os_version"] = processInfo.operatingSystemVersionString
        info["physical_memory"] = processInfo.physicalMemory
        
#if canImport(UIKit)
        // iOS/iPadOS device info.
        let device = UIDevice.current
        info["device_name"] = device.name
        info["device_model"] = device.model
        info["system_name"] = device.systemName
        
#elseif canImport(AppKit)
        // macOS device info.
        info["device_name"] = Host.current().localizedName ?? "Mac"
        info["device_model"] = "Mac"
        info["system_name"] = "macOS"

#endif
        
        // IP addresses.
        info["ip_addresses"] = getIPAddresses()
        
        // TB ports
        let ports = (try? ThunderboltDiscovery.discoverLocalPorts()) ?? []
        let tbPortsPayload: [[String: Any]] = ports.map { p in
            [
                "interface": p.interface,
                "portUUID": p.portUUID,
                "connectedToUUID": p.connectedToUUID as Any
            ]
        }
        info["tb_ports"] = tbPortsPayload
        
        info["tbConnections"] = extract_tb_data()
        info["ifaceMap"] = extract_interface()
        let connectedCount = ports.filter { $0.connectedToUUID != nil }.count
        print("Peer hello: tb_ports =", ports.count, "connected =", connectedCount)

//        print("Peer hello: tb_ports count =", tbPortsPayload.count)
//        if let first = tbPortsPayload.first {
//            print("Peer hello: first tb_port =", first)
//        }
        print(info)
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
    
    func start() {
        print("ClusterPeer starting")

        // Start receiving messages from leader
        receiveJSON(from: connection) { json in
            self.handleMessage(json)
        }

        // Send hello message to leader
        sendJSON(self.getDeviceInfo(), over: self.connection)
        
        // keep sending updates so TB disconnects get reflected in leader UI
        peerUpdateTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1.0, repeating: 1.5) // adjust interval if you want
        t.setEventHandler { [weak self] in
            self?.sendPeerUpdate()
        }
        t.resume()
        peerUpdateTimer = t

        connection.stateUpdateHandler = { state in
            print("Peer state:", state)

            switch state {
            case .waiting(let error):
                print("Peer waiting:", error)

            case .failed(let error):
                print("Peer failed:", error)
                self.peerUpdateTimer?.cancel()
                self.peerUpdateTimer = nil

            case .ready:
                print("Peer connected and ready")
                

            default:
                break
            }
        }
    }

    
    func handleMessage(_ json: [String: Any]) {
        guard let type = json["type"] as? String else { return }

        // First try MLX protocol decoding
        do {
            let decoded = try MLXMsgDecoder().decode(from: json)

            switch decoded {
//            case .launch(let launchMessage):
//                print("Received MLX launch for job:", launchMessage.job.jobID)
//                try RuntimeManager.shared.launch(launchMessage)
                
            // NEW FOR ERROR LOGGING, DELETE IF DOESNT WORK
            case .launch(let launchMessage):
                print("Received MLX launch for job:", launchMessage.job.jobID)

                do {
                    // tell leader we’re starting
                    sendJSON([
                        "type": MLXMessageType.status.rawValue,
                        "jobID": launchMessage.job.jobID,
                        "nodeID": self.nodeID,
                        "status": MLXJobStatus.starting.rawValue,
                        "message": "Launching rank \(launchMessage.node.rank)"
                    ], over: self.connection)

                    try RuntimeManager.shared.launch(launchMessage)

                    // if we get here, successfully handed off to terminal
                    sendJSON([
                        "type": MLXMessageType.status.rawValue,
                        "jobID": launchMessage.job.jobID,
                        "nodeID": self.nodeID,
                        "status": MLXJobStatus.running.rawValue,
                        "message": "Terminal opened"
                    ], over: self.connection)

                } catch {
                    let msg = (error as NSError).localizedDescription
                    print("[Peer] MLX launch failed:", msg)

                    // report failure to leader so leader UI can alert
                    sendJSON([
                        "type": MLXMessageType.status.rawValue,
                        "jobID": launchMessage.job.jobID,
                        "nodeID": self.nodeID,
                        "status": MLXJobStatus.failed.rawValue,
                        "message": msg
                    ], over: self.connection)
                    
                    // also show popup for peer
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: .mlxLaunchError,
                            object: nil,
                            userInfo: [
                                "jobID": launchMessage.job.jobID,
                                "nodeID": self.nodeID,
                                "message": msg
                            ]
                        )
                    }
                }
            // DELETE IF DOESN'T WORK
                
            case .stop(let stopMessage):
                print("Received MLX stop for job:", stopMessage.jobID)
                RuntimeManager.shared.stop(jobID: stopMessage.jobID)

            case .status(let statusMessage):
                print("Received MLX status:", statusMessage.status)
            }

            return
        } catch {
            // Not an MLX message — fall back to normal protocol
        }

        // Existing CSA protocol handling
        switch type {
        case "ack":
            print("Received ACK from leader")
            DispatchQueue.main.async {
                ClusterState.shared.totalPeers += 1
            }
            sendPeerReady()

        case "cluster_update":
            print("Received cluster update")
            ClusterState.shared.update(from: json)

        case "graph_update":
            print("Received graph update")
            GraphDecoder.decodeAndApply(json)

        default:
            print("Unknown message type:", type)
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


}


