//
//  DeviceDiscovery.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import Network
import Foundation
import SwiftUI
import Combine

let serviceType: String = "_clustersetupassistant._tcp"
let appName: String = "ClusterSetupAssistant"

struct DiscoveredDevice: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let endpoint: NWEndpoint
}



final class DeviceBrowser : ObservableObject{
    private var browser: NWBrowser?
    @Published var discoveredDevices: [DiscoveredDevice] = []

    
    init() {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wiredEthernet
        params.includePeerToPeer = true
        self.browser = NWBrowser(
            for: .bonjour(type: serviceType, domain: nil),
            using: params
        )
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
    }
    func start() {
        // Delivers the list of endpoints that have been discovered
        self.browser?.browseResultsChangedHandler = { results, changes  in
            for change in changes {
                
                switch change {
                case .added(let result):
                    if case let .service(name, _, _, _) = result.endpoint {
                        let device = DiscoveredDevice(
                            name: name,
                            endpoint: result.endpoint
                        )

                        DispatchQueue.main.async {
                            self.discoveredDevices.append(device)
                        }
                    }

                    
                case .removed(let result):
                    print("Removed \(result.endpoint)")
                    self.discoveredDevices.removeAll{ $0.endpoint == result.endpoint }
                    
                default:
                    print("no change")
                    break
                }
            }
        }
        self.browser?.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

/// Manages local Bonjour advertisement
final class DeviceListener : ObservableObject{
    private var listener: NWListener?

    init() {
        do {
            // Create service name. This should unique but also human readable
            let deviceName = Host.current().localizedName ?? "Mac"
            let shortID = String(UUID().uuidString.prefix(4))
            let serviceName = "\(appName) – \(deviceName) \(shortID)"
            
            let listener = try NWListener(using: .tcp)
            // Advertise via Bonjour
            listener.service = NWListener.Service(name: serviceName, type: serviceType, domain: nil)

            // Will be called when a matching service is identified
            listener.newConnectionHandler = { connection in
                // Accept and start the incoming connection
                connection.start(queue: .main)
            }
            
            // WIll be called when NWListener state changes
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
        } catch {
            // Handle initialization failure without throwing from global scope
            print("DeviceListener: Failed to create NWListener: \(error)")
            self.listener = nil
        }
    }
    func start() {
        listener?.start(queue: .main)
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }
}
