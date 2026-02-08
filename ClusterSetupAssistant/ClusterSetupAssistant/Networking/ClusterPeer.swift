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
    
    var clusterData: [String: Any] = [:]
    
    // Constructor.
    init(endpoint: NWEndpoint, nodeID: String) {
        
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wiredEthernet
        params.includePeerToPeer = true

        self.connection = NWConnection(to: endpoint, using: params)

        
        //Store unique ID.
        self.nodeID = nodeID
        
        //Get this device's name.
        self.hostname = Host.current().localizedName ?? "unknown"
    }
    
    // Gather device info
    private func getDeviceInfo() -> [String: Any] {
        var info: [String: Any] = [
            "type": "hello",
            "node_id": self.nodeID,
            "hostname": self.hostname,
            "dedupe_key": self.hostname + "_" + String(ProcessInfo.processInfo.physicalMemory)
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
    
    
    // Start connecting to leader.
    func start() {
        print("ClusterPeer starting")
        
        connection.stateUpdateHandler = handleStateUpdate
        connection.start(queue: .main)
    }
    
    func handleStateUpdate(state: NWConnection.State) {
            print("Peer state:", state)
            
            switch state {
            case .ready:
                print("Connected to ClusterLeader")
            

                receiveJSON(from: self.connection) { json in
                    guard let type = json["type"] as? String else { return }

                    switch type {
                    case "ack":
                        print("Received ACK from leader")
                        
                        self.clusterData["joined"] = true
                        DispatchQueue.main.async {
                                ClusterState.shared.totalPeers += 1
                            }
                        self.sendPeerReady()
                        
                    case "cluster_update":
                        ClusterState.shared.update(from: json)
                    
                    case "graph_update":
                        GraphDecoder.decodeAndApply(json)
                        
                    default:
                        print("Unknown message type:", type)
                    }
                }
                sendJSON(getDeviceInfo(), over: self.connection)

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


