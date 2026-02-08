//
//  DiscoveryService.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import Network
import Foundation
import SwiftUI
import Combine
import Observation

// Important to keep these short
let serviceType: String = "_csa._tcp"
let appName: String = "Cluster Setup Assistant"

/// Holds a device
struct Device: Identifiable, Hashable {
    let id: String
    let endpoint: NWEndpoint
    let txt: [String : String]
    
    // Helper to get the human readable name
    var name: String {
        if case let .service(name, _, _, _) = endpoint {
            return name
        }
        return "Unknown Device"
    }
    
    var isLeader: Bool {
        if let rank = txt["leader"]{
            return rank == "true" ? true : false
        }
        return false
    }
}

/// Service for exposing and discovering devices in the network
@Observable class DiscoveryService {  let leaderID = UUID().uuidString
    
    /// List of devices source of truth
    private var deviceSet: Set<Device> = []
    
    /// List of devices to be consumed
    var devices: [Device] {
        deviceSet.sorted { $0.name < $1.name }
    }
    
    private var listener: NWListener?
    private var browser: NWBrowser?
    
    var isLeader: Bool = false
    
    init(isLeader: Bool = false) {
        self.isLeader = isLeader
        
        // Only start browser, not listener yet
        self.startBrowser()
    }
    
    /// Starts the advertisement of this device
    private func startListener() {
        do {
            // Create service name. This should unique but also human readable
            let deviceName = Host.current().localizedName ?? "Mac"
            let serviceName = "\(appName) – \(deviceName)"
            
            let listener = try NWListener(using: .tcp)
            
            let deviceInfo: [String : String] = [
                "id": leaderID,
                "leader": String(self.isLeader)
            ]
            
            let txt = NWTXTRecord(deviceInfo)
            
            // Advertise via Bonjour
            listener.service = NWListener.Service(name: serviceName, type: serviceType, domain: nil, txtRecord: txt)

            // Called when a matching service is identified
            listener.newConnectionHandler = { connection in
                // Accept and start the incoming connection
                connection.start(queue: .main)
            }
            
            // Called when NWListener state changes
            listener.stateUpdateHandler = { newState in
                switch newState {
                case .ready:
                    print("DeviceListener: Listener ready on \(String(describing: listener.port))")
                case .failed(let error):
                    print("DeviceListener: Listener failed with error: \(error)")
                case .cancelled:
                    print("DeviceListener: Listener cancelled")
                default:
                    break
                }
            }

            self.listener = listener
            self.listener?.start(queue: .main)
            
        } catch {
            // Handle initialization failure
            print("DeviceListener: Failed to create NWListener: \(error)")
            self.listener = nil
        }
    }
    
    
    /// Starts browsing for devices with a given service name
    func startBrowser() {
        
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wiredEthernet
        params.includePeerToPeer = true
        
        self.browser = NWBrowser(for: .bonjourWithTXTRecord(type: serviceType, domain: nil), using: params)
        // Check if the object has been created successfully
        self.browser?.stateUpdateHandler = { newState in
            switch newState {
            case .ready:
                print("DeviceBrowser: Browsing ready")
                
            case .failed(let error):
                print("DeviceBrowser: Browsing failed with error: \(error)")
            default:
                break
            }
        }
        
        self.browser?.browseResultsChangedHandler = { results, changes  in
            
            let currentDevices = results.compactMap { result -> Device? in
                guard case let .bonjour(txtRecord) = result.metadata else { return nil }
                guard let id = txtRecord["id"] else {
                    return nil
                }
                return Device(
                    id: id,
                    endpoint: result.endpoint,
                    txt: txtRecord.dictionary
                )
            }

            self.deviceSet = Set(currentDevices)
        }
        self.browser?.start(queue: .main)
    }
    
    func start() {
        startListener()
    }
    
    func becomeLeader() {
        guard !isLeader else { return }
        isLeader = true
        
        // Stop and restart on a background queue to avoid blocking
        DispatchQueue.global(qos: .userInitiated).async {
            self.listener?.cancel()
            
            // Small delay
            Thread.sleep(forTimeInterval: 0.5)
            
            DispatchQueue.main.async {
                self.startListener()
                print("Re-advertised as leader")
            }
        }
    }
    
    deinit{
        browser?.cancel()
        listener?.cancel()
    }
}

