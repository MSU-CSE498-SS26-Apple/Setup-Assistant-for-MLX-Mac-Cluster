//
//  ClusterPeer.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Foundation
import Network
import Combine
import ServiceManagement

final class ClusterPeer {
    
    // MARK: - Properties

    private let connection: NWConnection
    private let nodeID: String

    var clusterData: [String: Any] = [:]

    private var portsCancellable: AnyCancellable?
    private var tbMonitor: ThunderboltMonitor?

    private var didSendHello = false
    private var didReceiveAck = false
    private var onDisconnect: (() -> Void)?

    
    private weak var navigationManager: NavigationManager?
    private weak var pythonEnvironment: PythonEnvironment?
    
    /// xpc
    private var _helperConnection: NSXPCConnection?
    private let connectionLock = NSLock()

    static let helperServiceName = "edu.msu.cse.capstone.ClusterSetupAssistant.Helper"
    static var helperServicePlist: String { helperServiceName + ".plist" }

    // MARK: - Lifecycle

    init(connection: NWConnection, nodeID: String, onDisconnect: (() -> Void)? = nil) {
        /// Register root helper for ip commands
        let daemonService = SMAppService.daemon(plistName: Self.helperServicePlist)
        do {
            if daemonService.status == .notRegistered {
                try daemonService.register()
            }
        } catch {
            print("[XPC] Daemon registration failed:", error)
        }

        self.connection = connection
        self.nodeID = nodeID
        self.onDisconnect = onDisconnect
    }
    
    private func helperConnection() -> NSXPCConnection {
        connectionLock.lock()
        defer { connectionLock.unlock() }

        if let existing = _helperConnection {
            return existing
        }

        let conn = NSXPCConnection(machServiceName: Self.helperServiceName,
                                   options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)

        conn.invalidationHandler = { [weak self] in
            print("[XPC] Connection invalidated")
            self?.clearConnection()
        }
        conn.interruptionHandler = { [weak self] in
            print("[XPC] Connection interrupted — helper may have crashed")
            self?.clearConnection()
        }

        conn.resume()
        _helperConnection = conn
        return conn
    }

    private func clearConnection() {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        _helperConnection?.invalidate()
        _helperConnection = nil
    }

    private func makeHelperProxy(errorHandler: @escaping (Error) -> Void) -> HelperProtocol? {
        let conn = helperConnection()
        return conn.remoteObjectProxyWithErrorHandler { [weak self] error in
            print("[XPC] Helper proxy error:", error)
            self?.clearConnection()
            errorHandler(error)
        } as? HelperProtocol
    }
    
    // MARK: - Messaging (Send)
    
    func requestLaunch(folderURL: URL, entryPointURL: URL, profile: MemoryProfile) {
        guard
            let scriptString = try? String(contentsOf: entryPointURL),
            let scriptData = scriptString.data(using: .utf8)
        else {
            print("[ClusterPeer] requestLaunch: failed to read script")
            return
        }

        let scriptBase64 = scriptData.base64EncodedString()
        let scriptRelativePath = entryPointURL.path.replacingOccurrences(of: folderURL.path + "/", with: "")

        var assets: [[String: String]] = []
        if let enumerator = FileManager.default.enumerator(at: folderURL, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                if fileURL.hasDirectoryPath { continue }
                if let data = try? Data(contentsOf: fileURL) {
                    let relative = fileURL.path.replacingOccurrences(of: folderURL.path + "/", with: "")
                    assets.append([
                        "relativePath": relative,
                        "base64Data": data.base64EncodedString()
                    ])
                }
            }
        }

        sendJSON([
            "type": "launch_request",
            "script_base64": scriptBase64,
            "script_relative_path": scriptRelativePath,
            "folder_name": folderURL.lastPathComponent,
            "assets": assets,
            "performance_profile": profile.rawValue,
            "initiator_node_id": nodeID
        ], over: connection)

        print("[ClusterPeer] Sent launch_request to leader")
        folderURL.stopAccessingSecurityScopedResource()
    }
    
    func requestContinue() {
        sendJSON([
            "type": "request_continue",
            "node_id": nodeID
        ], over: connection)
    }
    
    func requestLaunchScreen() {
        sendJSON([
            "type": "request_launch_screen",
            "node_id": nodeID
        ], over: connection)
    }
    
    func requestGraphScreen() {
        sendJSON([
            "type": "request_graph_screen",
            "node_id": nodeID
        ], over: connection)
    }
    
    private func sendPeerReady() {
        sendJSON([
            "type": "peer_ready",
            "node_id": nodeID
        ], over: self.connection)
    }
    

    /// Send updated TB + interface info to leader, using the latest known ports
    private func sendPeerUpdate(ports: [TBPort]) {
        let tbPortsPayload: [[String: Any]] = ports.map { p in
            [
                "interface": p.interface,
                "portUUID": p.portUUID,
                "connectedToUUID": p.connectedToUUID as Any
            ]
        }

        /// Device telemetry info for cluster health section
        let telemetryPayload: [String: Any] = [
            "gpu": GPUMonitor.shared.gpuString,
            "mem": MemoryMonitor.shared.memoryUsageString,
            "bw": MemoryMonitor.shared.bandwidthPercentString,
            "thermals": ThermalMonitor.shared.thermalStateString,
            "thermal_warning": ThermalMonitor.shared.thermalState == .serious || ThermalMonitor.shared.thermalState == .critical,
            "send_rate": ThroughputMonitor.shared.sendRateString,
            "receive_rate": ThroughputMonitor.shared.receiveRateString
        ]
        
        /// interpreter info for warnings
            let pythonInterpreter = pythonEnvironment?.selectedInterpreter
            let pythonVersion = pythonInterpreter?.version ?? "None"
            let mlxVersion = pythonInterpreter?.mlxVersion ?? "Not installed"

        let msg: [String: Any] = [
            "type": "peer_update",
            "node_id": self.nodeID,
            "tb_ports": tbPortsPayload,
            "ifaceMap": extract_interface(),
            "ip_addresses": getIPAddresses(),
            "telemetry": telemetryPayload,
            "python_version": pythonVersion,
            "mlx_version": mlxVersion
        ]

        let connectedCount = ports.filter { $0.connectedToUUID != nil }.count
        print("[Peer] Sending peer_update — \(ports.count) TB port(s), \(connectedCount) connected")

        sendJSON(msg, over: self.connection)
    }
    
    // MARK: - Device Info

    /// Gather device info for initial hello
    private func getDeviceInfo(ports: [TBPort]) -> [String: Any] {
        let tbPortsPayload: [[String: Any]] = ports.map { p in
            [
                "interface": p.interface,
                "portUUID": p.portUUID,
                "connectedToUUID": p.connectedToUUID as Any
            ]
        }

        /// Initial telemetry info for first connection
        let telemetryPayload: [String: Any] = [
            "gpu": GPUMonitor.shared.gpuString,
            "mem": MemoryMonitor.shared.memoryUsageString,
            "bw": MemoryMonitor.shared.bandwidthPercentString,
            "thermals": ThermalMonitor.shared.thermalStateString,
            "thermal_warning": ThermalMonitor.shared.thermalState == .serious || ThermalMonitor.shared.thermalState == .critical,
            "send_rate": ThroughputMonitor.shared.sendRateString,
            "receive_rate": ThroughputMonitor.shared.receiveRateString
        ]
        
        /// Python interpreter info for warnings section
        let pythonInterpreter = pythonEnvironment?.selectedInterpreter
        let pythonVersion = pythonInterpreter?.version ?? "None"
        let mlxVersion = pythonInterpreter?.mlxVersion ?? "Not installed"

        var info: [String: Any] = [
            "type": "hello",
            "node_id": self.nodeID,
            "dedupe_key": SystemInfo.hostName + "_" + String(ProcessInfo.processInfo.physicalMemory),
            "tb_ports": tbPortsPayload,
            "ifaceMap": extract_interface(),
            "device_name": SystemInfo.deviceName,
            "model_name": SystemInfo.modelName,
            "hostname": SystemInfo.hostName,
            "chip_name": SystemInfo.chipName,
            "unified_memory": SystemInfo.unifiedMemory,
            "ip_addresses": getIPAddresses(),
            "macOS_version": SystemInfo.operatingSystem,
            "telemetry": telemetryPayload,
            "python_version": pythonVersion,
            "mlx_version": mlxVersion
        ]

        let processInfo = ProcessInfo.processInfo
        info["os_version"] = processInfo.operatingSystemVersionString
        info["physical_memory"] = processInfo.physicalMemory

#if canImport(UIKit)
        let device = UIDevice.current
        info["device_name"] = device.name
        info["device_model"] = device.model
        info["system_name"] = device.systemName
#elseif canImport(AppKit)
        info["device_name"] = Host.current().localizedName ?? "Mac"
        info["device_model"] = "Mac"
        info["system_name"] = "macOS"
#endif

        info["ip_addresses"] = getIPAddresses()

        let connectedCount = ports.filter { $0.connectedToUUID != nil }.count
        print("[Peer] hello: tb_ports =", ports.count, "connected =", connectedCount)

        return info
    }

    /// Get IP addresses
    private func getIPAddresses() -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return [] }
        defer { freeifaddrs(ifaddr) }

        var addresses: [String] = []
        var ptr = ifaddr

        while let interface = ptr?.pointee {
            ptr = interface.ifa_next
            let name = String(cString: interface.ifa_name)
            guard name != "lo0",
                  interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)

            let ip = String(cString: hostname)
            if !ip.hasPrefix("127.") {
                addresses.append(ip)
            }
        }
        return addresses
    }

    /// For the telemetry timer updates
    private var latestTBPorts: [TBPort] = []
    private var telemetryTimer: Timer?
    
    
    // MARK: - Connection & Startup

    func start() {
        print("ClusterPeer starting")
        
        GPUMonitor.shared.startMonitor()
        MemoryMonitor.shared.startMonitor()
        ThermalMonitor.shared.startMonitor()
        ThroughputMonitor.shared.startMonitor()
        
        ClusterState.shared.setLocalNodeID(self.nodeID)
        
        DispatchQueue.main.async {
            ClusterState.shared.isConnectedAsPeer = true
        }
        
        print("[Peer] Control connection endpoint:", connection.currentPath?.remoteEndpoint)

        receiveJSON(from: connection) { [weak self] json in
            self?.handleMessage(json)
        }
        
        /// Subscribe to ClusterState's thunderboltPorts
        portsCancellable = ClusterState.shared.$thunderboltPorts
            .sink { [weak self] ports in
                guard let self else { return }

            /// Stores latest thunderbolt data
            self.latestTBPorts = ports

            if !self.didSendHello {
                let info = self.getDeviceInfo(ports: ports)
                sendJSON(info, over: self.connection)
                self.didSendHello = true
                return
            }

            if self.didReceiveAck {
                self.sendPeerUpdate(ports: ports)
            }
        }

        /// This timer is for updating the telemetry data
        self.telemetryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, self.didReceiveAck else { return }
            self.sendPeerUpdate(ports: self.latestTBPorts)
        }


        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            print("Peer state:", state)

            switch state {
            case .waiting(let error):
                print("Peer waiting:", error)

            case .failed(let error):
                print("Peer failed:", error)
                self.portsCancellable = nil
                DispatchQueue.main.async {
                    ClusterState.shared.isConnectedAsPeer = false
                    self.onDisconnect?()
                }

            case .ready:
                print("Peer connected and ready")

            default:
                break
            }
        }
        
        NotificationCenter.default.addObserver(
            forName: .requestGraphScreen,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self,
                  let userInfo = notification.userInfo,
                  let nodeID = userInfo["node_id"] as? String else { return }
            
            /// Send request to leader
            self.requestGraphScreen()
        }
        
        NotificationCenter.default.addObserver(
            forName: .requestLaunchScreen,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self,
                  let userInfo = notification.userInfo,
                  let nodeID = userInfo["node_id"] as? String else { return }
            
            /// Send request to leader
            self.requestLaunchScreen()
        }
    }
    
    // MARK: - Messaging (Receive)

    func handleMessage(_ json: [String: Any]) {
        guard let type = json["type"] as? String else { return }

        /// First try MLX protocol decoding
        do {
            let decoded = try MLXMsgDecoder().decode(from: json)

            switch decoded {
            case .launch(let launchMessage):
                let ts = { () -> String in
                    let f = DateFormatter()
                    f.dateFormat = "HH:mm:ss.SSS"
                    return f.string(from: Date())
                }
                
                print("[\(ts())] [Peer] Received MLX launch for job: \(launchMessage.job.jobID) rank=\(launchMessage.node.rank)")

                do {
                    print("[\(ts())] [Peer] Sending starting status")
                    sendJSON([
                        "type": MLXMessageType.status.rawValue,
                        "jobID": launchMessage.job.jobID,
                        "nodeID": self.nodeID,
                        "status": MLXJobStatus.starting.rawValue,
                        "message": "Launching rank \(launchMessage.node.rank)"
                    ], over: self.connection)
                    
                    print("[\(ts())] [Peer] Calling jobRunner.start()")

                    /// Extracting performance profile selection
                    let profile = MemoryProfile(rawValue: launchMessage.job.performanceProfile) ?? .balanced

                    try RuntimeManager.shared.launch(launchMessage, profile: profile)
                    print("[\(ts())] [Peer] jobRunner.start() returned")

                    print("[\(ts())] [Peer] Sending running status")
                    sendJSON([
                        "type": MLXMessageType.status.rawValue,
                        "jobID": launchMessage.job.jobID,
                        "nodeID": self.nodeID,
                        "status": MLXJobStatus.running.rawValue,
                        "message": "Terminal opened"
                    ], over: self.connection)
                    print("[\(ts())] [Peer] Running status sent")

                } catch {
                    let msg = (error as NSError).localizedDescription
                    print("[\(ts())] [Peer] MLX launch failed: \(msg)")
                    sendJSON([
                        "type": MLXMessageType.status.rawValue,
                        "jobID": launchMessage.job.jobID,
                        "nodeID": self.nodeID,
                        "status": MLXJobStatus.failed.rawValue,
                        "message": msg
                    ], over: self.connection)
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

            case .stop(let stopMessage):
                print("Received MLX stop for job:", stopMessage.jobID)
                RuntimeManager.shared.stop(jobID: stopMessage.jobID)

            case .status(let statusMessage):
                print("Received MLX status:", statusMessage.status)
            }

            return
        } catch {
            /// Not an MLX message — fall back to normal protocol
        }

        switch type {
        case "ack":
            print("Received ACK from leader")
            self.didReceiveAck = true

            let size = json["cluster_size"] as? Int ?? 0
            let leaderID = json["leader_node_id"] as? String

            DispatchQueue.main.async {
                if size > 0 {
                    ClusterState.shared.totalPeers = max(ClusterState.shared.totalPeers, size)
                }
                if let leaderID {
                    ClusterState.shared.leaderNodeID = leaderID
                    /// if localNodeID is set, you can also compute isLeader immediately:
                    if let myID = ClusterState.shared.localNodeID {
                        ClusterState.shared.isLeader = (myID == leaderID)
                    }
                }
            }

            sendPeerReady()

        case "cluster_update":
            print("Received cluster update")
            ClusterState.shared.update(from: json)

        case "graph_update":
            print("Received graph update")
            print("[Peer] graph_update received, ipAssignments keys:",
                      (json["ipAssignments"] as? [String: Any])?.keys.sorted() ?? [])
            GraphDecoder.decodeAndApply(json)
            
        case "configureThunderbolt":
            guard let script = json["script"] as? String else { return }

            let configuredIP = script.components(separatedBy: "\n")
                .first { $0.contains("ifconfig") && $0.contains("inet") && !$0.contains("bridge0") }
                .flatMap { line -> String? in
                    let parts = line.components(separatedBy: " ")
                    guard let idx = parts.firstIndex(of: "inet"), parts.count > idx + 1 else { return nil }
                    return parts[idx + 1]
                } ?? ""

            Task.detached(priority: .userInitiated) {
                do {
                    try await ThunderboltPreflight.shared.runAdminScript(script)
//                    guard let proxy = await self.makeHelperProxy(errorHandler: { error in
//                        print("[XPC] Could not reach helper:", error)
//                    }) else {
//                        print("[XPC] Failed to cast proxy — interface mismatch?")
//                        return
//                    }
//                    let result: String = await withCheckedContinuation { continuation in
//                        proxy.runCommand(cmd: script) { output in
//                            continuation.resume(returning: output)
//                        }
//                    }
//                    print("[XPC] Command output:", result)
                    
                    print("[ClusterPeer] TB configured, reporting IP:", configuredIP)
                    await MainActor.run {
                        sendJSON([
                            "type": "thunderboltConfigured",
                            "uuid": self.nodeID,
                            "ip": configuredIP
                        ], over: self.connection)
                    }
                } catch {
                    print("[ClusterPeer] TB config failed:", error)
                }
            }
            
        case "continue_pressed":
            if let nodeID = json["node_id"] as? String {
                DispatchQueue.main.async {
                    ClusterState.shared.continuePressedByNode = nodeID
                }
            }
        
            
        case "view_change":
            guard let viewRaw = json["view"] as? String,
                  let view = NavigationManager.ViewType(rawValue: viewRaw),
                let pressedNodeID = json["continue_pressed_by"] as? String else { return }
            
            
            print("[Peer] Leader changed view to: \(view.rawValue)")
            
            DispatchQueue.main.async {
                ClusterState.shared.continuePressedByNode = pressedNodeID
                
                if pressedNodeID != self.nodeID {
                    self.navigationManager?.navigateTo(view)
                }
            }


        default:
            print("Unknown message type:", type)
        }
    }
    
    // MARK: View Change
    func setNavigationManager(_ manager: NavigationManager) {
        self.navigationManager = manager
    }
    
    // MARK: Interpreters
    func setPythonEnvironment(_ pythonEnv: PythonEnvironment) {
        self.pythonEnvironment = pythonEnv
    }

}
