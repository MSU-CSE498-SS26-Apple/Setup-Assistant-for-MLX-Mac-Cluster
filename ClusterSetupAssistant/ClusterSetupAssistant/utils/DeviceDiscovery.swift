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
let appName: String = "CSA"

/// Holds a device
struct Device: Identifiable, Hashable {
    let id: String
    let endpoint: NWEndpoint
    
    // Helper to get the human readable name
    var name: String {
        if case let .service(name, _, _, _) = endpoint {
            return name
        }
        return "Unknown Device"
    }
}

/// Service for exposing and discovering devices in the network
@Observable class DiscoveryService {
    /// List of devices source of truth
    private var deviceSet: Set<Device> = []
    
    /// List of devices to be consumed
    var devices: [Device] {
        deviceSet.sorted { $0.name < $1.name }
    }
    
    private var listener: NWListener?
    private var browser: NWBrowser?
    
    init() {
        // Initialize advertiser and Browser
        self.startListener()
        self.startBrowser()
        
    }
    
    /// Starts the advertisement of this device
    private func startListener() {
        do {
            // Create service name. This should unique but also human readable
            let deviceName = Host.current().localizedName ?? "Mac"
            let shortID = String(UUID().uuidString.prefix(4))
            let serviceName = "\(appName) – \(deviceName) (\(shortID))"
            
            let listener = try NWListener(using: .tcp)
            
            // Advertise via Bonjour
            listener.service = NWListener.Service(name: serviceName, type: serviceType, domain: nil)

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
        
        self.browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil),using: params)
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
            for change in changes {
                switch change {
                    
                    // A new service appeared in the network -> add to devices
                    case .added(let result):
                        print("Added \(result.endpoint)")
                        // Get the NWEndpoint.service (Bonjour) endpoint
                        if case let .service(name, _, _, _) = result.endpoint {
                            print("Found Hostname: \(name)")
                            let newDevice = Device(id: result.endpoint.debugDescription, endpoint: result.endpoint)
                            self.deviceSet.insert(newDevice)
                        }
                        
                    // A service went offline or device left the network -> remove device
                    case .removed(let result):
                        print("Removed \(result.endpoint)")
                        self.deviceSet.remove(Device(id: result.endpoint.debugDescription, endpoint: result.endpoint))
                    
                    // The service is the same, but its metadata (TXT records) or IP changed -> update device
                    case .changed(let old, let new, _):
                        print("Changed \(old.endpoint) to \(new.endpoint)")
                        self.deviceSet.remove(Device(id: old.endpoint.debugDescription, endpoint: old.endpoint))
                        let updated = Device(id: new.endpoint.debugDescription, endpoint: new.endpoint)
                        self.deviceSet.insert(updated)
                        
                    default:
                        print("No change")
                        break
                }
            }
        }
        self.browser?.start(queue: .main)
    }
    
    deinit{
        browser?.cancel()
        listener?.cancel()
    }
}

