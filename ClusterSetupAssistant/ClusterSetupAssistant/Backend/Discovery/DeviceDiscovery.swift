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

private let kServiceType = "_csa._tcp"
private let kAppName     = "Cluster Setup Assistant"

/// Represents a single peer discovered on the local network.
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

/// Advertises this device and discovers peers via Bonjour.
/// Instantiating once at the app level and pass through the environment.
@Observable
final class DiscoveryService {

    var devices: [Device] {
        deviceSet.sorted { $0.name < $1.name }
    }

    private(set) var isLeader: Bool = false
    private(set) var listener: NWListener?

    let deviceID = UUID().uuidString
    var leaderID: String { deviceID }

    private var deviceSet: Set<Device> = []
    private var browser: NWBrowser?
    private var isTransitioningToLeader = false

    private let networkQueue = DispatchQueue(
        label: "com.clustersetup.discovery",
        qos: .userInitiated
    )

    init() {
        print("[DiscoveryService] init() — deviceID: \(deviceID)")
        startListener(asLeader: false, onConnection: nil, onReady: nil)
        startBrowser()
    }

    func start() {
        print("[DiscoveryService] start() called — no-op, already running from init()")
    }

    /// Promotes this device to leader and restarts the listener.
    func becomeLeader(
        onConnection: ((NWConnection) -> Void)? = nil,
        onReady: (() -> Void)? = nil
    ) {
        print("[DiscoveryService] becomeLeader() called — isLeader=\(isLeader) isTransitioning=\(isTransitioningToLeader)")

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

        print("[DiscoveryService] Cancelling listener \(ObjectIdentifier(existingListener)), waiting for .cancelled...")

        existingListener.stateUpdateHandler = { [weak self] state in
            print("[DiscoveryService] Transitioning listener state: \(state)")
            guard case .cancelled = state, let self else { return }
            print("[DiscoveryService] Listener cancelled — starting leader replacement")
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

            let listener = try NWListener(using: .tcp)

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
                    print("[DiscoveryService] Accepted connection — forwarding to ClusterLeader")
                    onConnection(connection)
                } else {
                    print("[DiscoveryService] Rejecting connection (discovery phase)")
                    connection.cancel()
                }
            }

            listener.start(queue: networkQueue)
            print("[DiscoveryService] Listener \(ObjectIdentifier(listener)) started (asLeader=\(asLeader))")

            self.listener = listener

        } catch {
            ErrorState.shared.reportError("Device listener start failure: \(error.localizedDescription)")
            
            print("[DiscoveryService] ERROR — Failed to create listener: \(error)")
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
            print("[DiscoveryService] Listener \(id) READY — leader=\(isLeader)")
            
            if let onReady {
                DispatchQueue.main.async { onReady() }
            }
        case .failed(let error):
            Logger.discovery.error("Listener \(idString) FAILED: \(error.localizedDescription)")
            ErrorState.shared.reportError("Listener failure: \(error.localizedDescription)")
            
            print("[DiscoveryService] Listener \(id) FAILED: \(error)")
        case .cancelled:
            print("[DiscoveryService] Listener \(id) cancelled")
        case .waiting(let error):
            print("[DiscoveryService] Listener \(id) waiting: \(error)")
        default:
            break
        }
    }

    private func startBrowser() {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wiredEthernet
        params.includePeerToPeer     = true

        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: kServiceType, domain: nil),
            using: params
        )

        browser.stateUpdateHandler = { [weak self] state in
            self?.handleBrowserState(state)
        }

        browser.browseResultsChangedHandler = { [weak self] results, changes in
            print("[DiscoveryService] browseResultsChanged — \(results.count) result(s)")
            for change in changes {
                switch change {
                case .added(let r): print("[DiscoveryService] + \(r.endpoint)")
                case .removed(let r): print("[DiscoveryService] - \(r.endpoint)")
                case .changed(let old, let new, _):
                    print("[DiscoveryService] ~ \(old.endpoint) -> \(new.endpoint)")
                case .identical: break
                @unknown default: break
                }
            }
            self?.updateDevices(from: results)
        }

        browser.start(queue: networkQueue)
        self.browser = browser
        print("[DiscoveryService] Browser started")
    }

    private func handleBrowserState(_ state: NWBrowser.State) {
        switch state {
        case .ready: print("[DiscoveryService] Browser READY")
        case .failed(let e): print("[DiscoveryService] Browser FAILED: \(e)")
        case .cancelled: print("[DiscoveryService] Browser cancelled")
        default: break
        }
    }

    private func updateDevices(from results: Set<NWBrowser.Result>) {
        let discovered = Set(results.compactMap { result -> Device? in
            guard case let .bonjour(txtRecord) = result.metadata,
                  let id = txtRecord["did"],
                  id != deviceID
            else { return nil }

            var txt = txtRecord.dictionary
            if let ldr = txt["ldr"] {
                txt["leader"] = ldr == "1" ? "true" : "false"
            }

            return Device(id: id, endpoint: result.endpoint, txt: txt)
        })

        print("[DiscoveryService] updateDevices — \(discovered.count) peer(s) after filtering self")

        DispatchQueue.main.async {
            self.deviceSet = discovered
        }
    }

    deinit {
        print("[DiscoveryService] deinit")
        browser?.cancel()
        listener?.cancel()
    }
}
