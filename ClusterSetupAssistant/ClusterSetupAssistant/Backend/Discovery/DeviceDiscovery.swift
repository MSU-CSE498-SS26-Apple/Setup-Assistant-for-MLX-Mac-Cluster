//
//  DiscoveryService.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/29/26.
//

import Network
import Foundation
import Observation
import os
import ServiceManagement

private let kServiceType = "_csa._tcp"
private let kAppName     = "Cluster Setup Assistant"

/// A peer discovered on the local network via Bonjour.
struct Device: Identifiable, Hashable {

    let id: String
    let endpoint: NWEndpoint
    let txt: [String: String]

    var name: String {
        if case let .service(name, _, _, _) = endpoint { return name }
        return "Unknown Device"
    }

    var isLeader: Bool {
        txt["leader"] == "true"
    }
}

/// Advertises this device and discovers peers via Bonjour over Wi-Fi peer-to-peer.
///
/// Instantiate once at app startup and pass through the SwiftUI environment.
/// Discovery starts automatically on `init()`
@Observable
final class DiscoveryService {

    var devices: [Device] {
        deviceSet.sorted { $0.name < $1.name }
    }
    
    static weak var shared: DiscoveryService?
    var leader: ClusterLeader?

    private(set) var isLeader: Bool = false
    private(set) var listener: NWListener?
    var discoveryMonitor: ThunderboltMonitor?

    let deviceID = UUID().uuidString
    var leaderID: String { deviceID }

    private var deviceSet: Set<Device> = []
    private var browser: NWBrowser?
    private var isTransitioningToLeader = false

    private let networkQueue = DispatchQueue(
        label: "com.clustersetup.discovery",
        qos: .userInitiated
    )

    
    // xpc
    static let helperServiceName = "edu.msu.cse.capstone.ClusterSetupAssistant.Helper"
    static var helperServicePlist: String { helperServiceName + ".plist" }
    
    private let helperConnection: NSXPCConnection
    
    init() {
        // Register root helper for ip commands
        let daemonService = SMAppService.daemon(plistName: Self.helperServicePlist)
        do {
            try daemonService.register()
        } catch {
            print("[XPC] Daemon registration failed:", error)
        }
        
        // XPC — helper (privileged commands)
        let helperConn = NSXPCConnection(machServiceName: Self.helperServiceName)
        helperConn.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        helperConn.interruptionHandler   = { print("[XPC] Helper connection interrupted") }
        helperConn.invalidationHandler   = { print("[XPC] Helper connection invalidated") }
        helperConn.resume()
        self.helperConnection = helperConn
        
        DiscoveryService.shared = self
        Logger.discovery.info("[DiscoveryService] init() — deviceID: \(self.deviceID)")
        
        startListener(asLeader: false, onConnection: nil, onReady: nil)
        startBrowser()
        
        self.discoveryMonitor = ThunderboltMonitor { [weak self] ports in
            ClusterState.shared.updateThunderboltPorts(ports)
            self?.leader?.refreshSelfInfo(ports: ports)
        }
        self.discoveryMonitor?.start()
    }

    /// Re-advertises this device as the cluster leader and begins accepting TCP peer connections.
    ///
    /// Tears down the existing Bonjour listener, restarts it with `ldr=1` in the TXT record,
    /// then calls `onReady` once the listener is live and `onConnection` for each incoming peer.
    /// Subsequent calls while a transition is already in progress are ignored.
    func becomeLeader(
        onConnection: ((NWConnection) -> Void)? = nil,
        onReady: (() -> Void)? = nil
    ) {
        Logger.discovery.info("[DiscoveryService] becomeLeader() called — isLeader=\(self.isLeader) isTransitioning=\(self.isTransitioningToLeader)")

        guard !isLeader, !isTransitioningToLeader else {
            print("[DiscoveryService] becomeLeader() IGNORED — already leader or transition in flight")
            return
        }

        isLeader = true
        isTransitioningToLeader = true

        guard let existingListener = listener else {
            isTransitioningToLeader = false
            startListener(asLeader: true, onConnection: onConnection, onReady: onReady)
            return
        }

        let listenerIdStr = String(describing: ObjectIdentifier(existingListener))
        Logger.discovery.info("[DiscoveryService] Cancelling listener \(listenerIdStr), waiting for .cancelled...")

        existingListener.stateUpdateHandler = { [weak self] state in
            Logger.discovery.debug("[DiscoveryService] Transitioning listener state: \(String(describing: state))")
            guard case .cancelled = state, let self else { return }
            Logger.discovery.info("[DiscoveryService] Listener cancelled — starting leader replacement")
            self.listener = nil
            self.isTransitioningToLeader = false
            self.startListener(asLeader: true, onConnection: onConnection, onReady: onReady)
        }
        existingListener.cancel()
    }

    private func startListener(
        asLeader: Bool,
        onConnection: ((NWConnection) -> Void)?,
        onReady: (() -> Void)?
    ) {
        do {
            let deviceName  = Host.current().localizedName ?? "Mac"
            let serviceName = "\(kAppName) - \(deviceName)"

            let params = NWParameters.tcp
            params.prohibitedInterfaceTypes = [.wiredEthernet]
            params.includePeerToPeer = true

            let listener = try NWListener(using: params)

            let txtRecord = NWTXTRecord(["did": deviceID, "ldr": asLeader ? "1" : "0"])

            listener.service = NWListener.Service(
                name: serviceName,
                type: kServiceType,
                domain: nil,
                txtRecord: txtRecord
            )

            listener.stateUpdateHandler = { [weak self] state in
                self?.handleListenerState(state, id: ObjectIdentifier(listener), onReady: onReady)
            }

            listener.newConnectionHandler = { connection in
                if let onConnection {
                    Logger.discovery.debug("[DiscoveryService] Accepted connection — forwarding to ClusterLeader")
                    onConnection(connection)
                } else {
                    Logger.discovery.debug("[DiscoveryService] Rejecting connection (discovery phase)")
                    connection.cancel()
                }
            }

            listener.start(queue: networkQueue)
            let newListenerIdStr = String(describing: ObjectIdentifier(listener))
            Logger.discovery.info("[DiscoveryService] Listener \(newListenerIdStr) started (asLeader=\(asLeader))")

            self.listener = listener

        } catch {
            Logger.discovery.error("[DiscoveryService] ERROR — Failed to create listener: \(error.localizedDescription)")
            ErrorState.shared.reportError("Device listener start failure: \(error.localizedDescription)")
            self.listener = nil
        }
    }

    private func handleListenerState(
        _ state: NWListener.State,
        id: ObjectIdentifier,
        onReady: (() -> Void)?
    ) {
        let idString = String(describing: id)

        switch state {
        case .ready:
            Logger.discovery.info("[DiscoveryService] Listener \(idString) READY — leader=\(self.isLeader)")
            
            if let onReady {
                DispatchQueue.main.async { onReady() }
            }
        case .failed(let error):
            Logger.discovery.error("Listener \(idString) FAILED: \(error.localizedDescription)")
            ErrorState.shared.reportError("Listener failure: \(error.localizedDescription)")
        case .cancelled:
            Logger.discovery.info("[DiscoveryService] Listener \(idString) cancelled")
        case .waiting(let error):
            Logger.discovery.debug("[DiscoveryService] Listener \(idString) waiting: \(error.localizedDescription)")
        default:
            break
        }
    }

    private func startBrowser() {
        let params = NWParameters.tcp
        params.prohibitedInterfaceTypes = [.wiredEthernet]
        params.includePeerToPeer     = true
        

        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: kServiceType, domain: nil),
            using: params
        )

        browser.stateUpdateHandler = { [weak self] state in
            self?.handleBrowserState(state)
        }

        browser.browseResultsChangedHandler = { [weak self] results, changes in
            Logger.discovery.debug("[DiscoveryService] browseResultsChanged — \(results.count) result(s)")
            for change in changes {
                switch change {
                case .added(let r): Logger.discovery.debug("[DiscoveryService] + \(String(describing: r.endpoint))")
                case .removed(let r): Logger.discovery.debug("[DiscoveryService] - \(String(describing: r.endpoint))")
                case .changed(let old, let new, _):
                    Logger.discovery.debug("[DiscoveryService] ~ \(String(describing: old.endpoint)) -> \(String(describing: new.endpoint))")
                case .identical: break
                @unknown default: break
                }
            }
            self?.updateDevices(from: results)
        }

        browser.start(queue: networkQueue)
        self.browser = browser
        Logger.discovery.info("[DiscoveryService] Browser started")
    }

    private func handleBrowserState(_ state: NWBrowser.State) {
        switch state {
        case .ready: Logger.discovery.info("[DiscoveryService] Browser READY")
        case .failed(let e): 
            Logger.discovery.error("[DiscoveryService] Browser FAILED: \(e.localizedDescription)")
            ErrorState.shared.reportError("Device browsing failure: \(e.localizedDescription)")
        case .cancelled: Logger.discovery.info("[DiscoveryService] Browser cancelled")
        default: break
        }
    }

    private func updateDevices(from results: Set<NWBrowser.Result>) {

        var updatedSet = Set<Device>()

        for result in results {

            guard case let .bonjour(txtRecord) = result.metadata,
                  let id = txtRecord["did"],
                  id != deviceID
            else { continue }

            var txt = txtRecord.dictionary
            if let ldr = txt["ldr"] {
                txt["leader"] = ldr == "1" ? "true" : "false"
            }

            let device = Device(id: id, endpoint: result.endpoint, txt: txt)

            updatedSet.update(with: device)
        }

        Logger.discovery.info("[DiscoveryService] updateDevices — \(updatedSet.count) peer(s) after filtering self")

        DispatchQueue.main.async {
            self.deviceSet = updatedSet
        }
    }

    deinit {
        Logger.discovery.info("[DiscoveryService] deinit")
        browser?.cancel()
        listener?.cancel()
    }
}
