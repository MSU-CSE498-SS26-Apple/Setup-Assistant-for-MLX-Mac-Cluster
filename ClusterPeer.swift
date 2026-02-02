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

    // Constructor.
    init(endpoint: NWEndpoint, nodeID: String) {
        
        // Create TCP connection with leader at given endpoint.
        self.connection = NWConnection(to: endpoint, using: .tcp)
        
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
            "hostname": self.hostname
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
        info["system_version"] = device.systemVersion
        
        #elseif canImport(AppKit)
        // macOS device info.
        info["device_name"] = Host.current().localizedName ?? "Mac"
        info["device_model"] = "Mac"
        info["system_name"] = "macOS"
        info["system_version"] = processInfo.operatingSystemVersionString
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
    
    // Handler to monitor connection.
    func handleStateUpdate(state: NWConnection.State) {
        print("Peer state:", state)
        
            switch state {
            case .ready:
                print("Connected to ClusterLeader")
                
                // Send device info
                sendJSON(getDeviceInfo(), over: self.connection)

                // Start listening for messages from leader
                receiveJSON(from: self.connection) { json in
                    
                    guard let type = json["type"] as? String else { return }

                    if type == "ack" {
                        print("Received ACK from leader")
                    }
                }

            case .failed(let error):
                print("Peer failed:", error)

            default:
                break
            }

    }

    // Start connecting to leader.
    func start() {
        print("ClusterPeer starting")
        
        connection.stateUpdateHandler = handleStateUpdate
        connection.start(queue: .main)
    }
}
