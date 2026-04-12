//
//  DiscoveryView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is the main screen for node discovery and where everything dynamic happens.
//

import SwiftUI
import Network
import AppKit

struct DiscoveryView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(Devices.self) var devices
    @Environment(LeaderHolder.self) private var leaderholder
    @Environment(PythonEnvironment.self) private var pythonEnvironment: PythonEnvironment
    @Environment(NavigationManager.self) private var navigationManager
    
    @ObservedObject private var clusterState = ClusterState.shared
    @ObservedObject private var graphState = GraphState.shared
    
    @State private var graphRebuildWorkItem: DispatchWorkItem?
    @State private var frozenNodeOrder: [String]? = nil
    
    @Environment(AreNodesFound.self) private var areNodesFound
    
    @Environment(DiscoveryService.self) private var discoveryService
    @State private var localNodeID = UUID().uuidString
    
    @State var selectedIndex: Int? = nil
    @State private var navigateToLaunch = false
    @State private var navigateToGraph = false
    
    private func missingRingConnections(graph: GraphModel) -> [String] {
        let nodes = graph.nodes
        let nodeCount = nodes.count

        guard nodeCount > 1 else { return [] }

        func edgeKey(_ a: String, _ b: String) -> String {
            [a, b].sorted().joined(separator: "|")
        }

        let existingEdges = Set(
            graph.edges.compactMap { edge -> String? in
                guard edge.from < nodeCount, edge.to < nodeCount else { return nil }
                let a = nodes[edge.from].hostUUID
                let b = nodes[edge.to].hostUUID
                return edgeKey(a, b)
            }
        )

        var missing: [String] = []

        if nodeCount == 2 {
            let a = nodes[0]
            let b = nodes[1]
            if !existingEdges.contains(edgeKey(a.hostUUID, b.hostUUID)) {
                missing.append("\(a.deviceName) and \(b.deviceName)")
            }
            return missing
        }

        for i in 0..<nodeCount {
            let a = nodes[i]
            let b = nodes[(i + 1) % nodeCount]

            if !existingEdges.contains(edgeKey(a.hostUUID, b.hostUUID)) {
                missing.append("\(a.deviceName) and \(b.deviceName)")
            }
        }

        return missing
    }
    
    private func isRingTopology(graph: GraphModel, nodeCount: Int) -> Bool {
        if nodeCount <= 1 { return false }

        // 2-node: one connection between the two macs
        if nodeCount == 2 {
            return graph.edges.count == 1
        }

        // for 3+ nodes, a ring should have exactly N edges
        guard graph.edges.count == nodeCount else { return false }

        var degree = Array(repeating: 0, count: nodeCount)

        for edge in graph.edges {
            guard edge.from < nodeCount, edge.to < nodeCount else { return false }
            degree[edge.from] += 1
            degree[edge.to] += 1
        }

        // every node in a ring should have degree 2
        return degree.allSatisfy { $0 == 2 }
    }

    private func devicesNeedingReconnect(graph: GraphModel, nodeCount: Int) -> [String] {
        guard nodeCount > 1 else { return [] }

        var degree = Array(repeating: 0, count: nodeCount)

        for edge in graph.edges {
            guard edge.from < nodeCount, edge.to < nodeCount else { continue }
            degree[edge.from] += 1
            degree[edge.to] += 1
        }

        if nodeCount == 2 {
            return degree.enumerated()
                .filter { $0.element < 1 }
                .map { graph.nodes[$0.offset].deviceName }
        }

        return degree.enumerated()
            .filter { $0.element < 2 }
            .map { graph.nodes[$0.offset].deviceName }
    }
    
    private var canContinue: Bool {
        if let pressedBy = clusterState.continuePressedByNode {
            return clusterState.localNodeID == pressedBy
        }
//        if fatalError {
//            return false
//        }
        return true
    }
    
    private var showMain: Bool {
        if clusterState.continuePressedByNode == nil || clusterState.continuePressedByNode == clusterState.localNodeID {
                return true
        }
        
        return false
    }
    
    private var fatalError: Bool {
        if pythonEnvironment.installations.isEmpty {
            return true
        }
        
        if !pythonEnvironment.hasMLXAvailable {
            return true
        }
        
        if !incompatibleDevices.isEmpty {
            return true
        }
        
        return false
    }
    
    private var incompatibleDevices: [DeviceInfo] {
            let minimumMajor = 26
            let minimumMinor = 2
            
            return devices.devices.filter { device in
                let versionString = device.macOSVersion
                
                // Remove prefix
                var cleanVersion = versionString
                if cleanVersion.hasPrefix("Version ") {
                    cleanVersion = String(cleanVersion.dropFirst("Version ".count))
                }
                
                cleanVersion = cleanVersion.components(separatedBy: " (").first ?? cleanVersion
                
                let components = cleanVersion.split(separator: ".").map(String.init)
                
                guard components.count >= 2,
                      let major = Int(components[0]),
                      let minor = Int(components[1]) else {
                    print("Failed to parse version: \(versionString) -> \(cleanVersion)")
                    return true
                }
                
                //print("Device: \(device.deviceName), parsed version: \(major).\(minor), incompatible: \(major < minimumMajor || (major == minimumMajor && minor < minimumMinor))")
                
                if major < minimumMajor { return true }
                if major == minimumMajor && minor < minimumMinor { return true }
                return false
            }
        }
    
    private func handleContinuePressed() {
        let myID = clusterState.localNodeID ?? localNodeID
        if clusterState.isLeader || leaderholder.leader != nil {
            leaderholder.leader?.broadcastContinuePressed(by: myID)
        } else {
            NotificationCenter.default.post(
                name: .requestContinue,
                object: nil,
                userInfo: ["node_id": myID]
            )
            
            DispatchQueue.main.async {
                ClusterState.shared.continuePressedByNode = myID
            }
        }
    }
    
    private func handleLaunchContinuePressed() {
        let myID = clusterState.localNodeID ?? localNodeID
        if clusterState.isLeader || leaderholder.leader != nil {
            leaderholder.leader?.leaderViewChanged(to: .launch)
        } else {
            NotificationCenter.default.post(
                name: .requestLaunchScreen,
                object: nil,
                userInfo: ["node_id": myID]
            )
            
        }
    }
    
    private func handleGraphContinuePressed() {
        let myID = clusterState.localNodeID ?? localNodeID
        if clusterState.isLeader || leaderholder.leader != nil {
            leaderholder.leader?.leaderViewChanged(to: .graph)
        } else {
            NotificationCenter.default.post(
                name: .requestGraphScreen,
                object: nil,
                userInfo: ["node_id": myID]
            )
            
        }
    }
    
    private func updateDevicesFromCluster(_ peers: [[String: Any]]) {
        DispatchQueue.main.async {
            let updatedDevices: [DeviceInfo] = peers.compactMap { peer in
                guard let hostname = peer["hostname"] as? String else { return nil }
                
                let tb = (peer["tbConnections"] as? String) ?? ""
                let iface = (peer["ifaceMap"] as? String) ?? ""
                
                let macOSVersion = peer["macOS_version"] as? String ??
                                    peer["os_version"] as? String ??
                                    "Unknown"
                
                return DeviceInfo(
                    tbConnections: tb,
                    ifaceMap: iface,
                    deviceName: peer["device_name"] as? String ?? "",
                    modelName: peer["model_name"] as? String ?? "",
                    hostname: hostname,
                    chipName: peer["chip_name"] as? String ?? "",
                    unifiedMemory: peer["unified_memory"] as? String ?? "",
                    macOSVersion: macOSVersion
                )
            }

            if !updatedDevices.isEmpty {
                devices.devices = updatedDevices
            }

            print("[DEBUG] cluster peers:", peers.count,
                  "updatedDevices:", updatedDevices.count,
                  "final devices:", devices.devices.count)
        }
    }
    
    @State var firstLaunch: Bool = true
    
    @State private var errorState = ErrorState.shared
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack {
                    if !areNodesFound.b {
                        Spacer()
                            .frame(height: 45)
                        
                        Text("Setting Up a Mac Cluster")
                            .font(.largeTitle)
                            .bold()
                            .frame(height: 30)
                        
                        Spacer()
                            .frame(height: 55 - 30)
                        DiscoveredDevicesView()
                        
                        Spacer()
                            .frame(height: 30 - 20)
                        
                        if pythonEnvironment.installations.isEmpty {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                Text("There are no Python interpreters available on this device.")
                                    .font(.caption)
                                    .fontWeight(.medium)
                            }
                                .foregroundStyle(.red)
                                                    
                        } else {
                            // no mlx on any interpreter
                            if !pythonEnvironment.hasMLXAvailable {
                                HStack {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                    Text("MLX is not installed on any Python interpreters.")
                                        .font(.caption)
                                        .fontWeight(.medium)
                                }
                                    .foregroundStyle(.red)
                            }
                        }
                        
                        if !incompatibleDevices.isEmpty {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                Text("Device(s) need MacOS 26.2 or higher")
                                    .font(.caption)
                                    .fontWeight(.medium)
                            }
                                .foregroundStyle(.red)
                        
                        }
                        
                        Spacer()


                        Text("To add a device to the Mac Cluster, make sure it is powered on, running macOS 26.2 or later, with Wi-Fi enabled, and has this app opened.")
                            .multilineTextAlignment(.center)
                            .frame(width: 350, height: 60)
                        
                        if showMain {
                            Spacer()
                                .frame(height: 40)
                            
                        } else {
                            Spacer()
                                .frame(height: 20)
                            
                            HStack(spacing: 20) {
                                Image(systemName: "chart.xyaxis.line")
                                    .foregroundColor(.blue)
                                    .font(.system(size: 30))
                                    .symbolEffect(.pulse)
                                
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Confirm cluster topology to continue.")
                                        .font(.headline)
                                        .bold()
                                    
                                    if let graph = graphState.graph {
                                        Text("\(graph.nodes.count) nodes detected")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            .padding(.bottom, 10)
                        }
                    } else {
                        VStack(spacing: 0) {
                            if let graph = graphState.graph {
//                                let hasConnections = !graph.edges.isEmpty
                                GeometryReader { geo in
                                    let UIGraph = ConvertGraph(size: geo.size, graph: graph)
                                    GraphView(graph: UIGraph)
                                }
                                Spacer().frame(height: 40)
                                
                                let nodeCount = graph.nodes.count
                                let ringDetected = isRingTopology(graph: graph, nodeCount: nodeCount)
                                let missingConnections = missingRingConnections(graph: graph)

                                if nodeCount <= 1 {
                                    VStack(spacing: 4) {
                                        Text("Single-Device Mode")
                                            .font(.title2)
                                            .bold()
                                        Text("MLX will run locally on this Mac.")
                                            .font(.body)
                                            .foregroundStyle(.secondary)
                                        Text("Connect another Mac via Thunderbolt to enable distributed job launch.")
                                            .font(.body)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(height: 100)
                                } else if ringDetected {
                                    Text("Ring Topology Detected")
                                        .font(.largeTitle)
                                        .bold()
                                        .frame(height: 60)
                                } else if !missingConnections.isEmpty {
                                    VStack(spacing: 4) {
                                        Text("Connection Interrupted")
                                            .font(.title2)
                                            .bold()
                                            .foregroundStyle(.red)
                                        Text("Reconnect Thunderbolt cable(s) between: \(missingConnections.joined(separator: "; "))")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(height: 60)
                                } else {
                                    VStack(spacing: 4) {
                                        Text("No Thunderbolt Connections Detected")
                                            .font(.title2)
                                            .bold()
                                        Text("Connect Thunderbolt cables between devices")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(height: 60)
                                }
                                
                            } else {
                                ProgressView("Building topology…")
                                    .frame(width: 600, height: 360)
                            }
                            
                            Spacer().frame(height: 30)
                        }
                        .frame(width: 700, height: 460)
                    }
                }
                .frame(height: 460)
                .animation(.easeInOut(duration: 0.5), value: areNodesFound.b)
                .onChange(of: areNodesFound.b) { oldValue, newValue in
                    if newValue {
                        buildGraphAndContinue()
                    }
                }
                
                ZStack {
                    if !areNodesFound.b {
                        Text("Click continue once all your devices are connected.")
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .transition(.opacity)
                    }
                }
                .frame(height: 10)
                .animation(.easeInOut(duration: 1), value: areNodesFound.b)
//                .onReceive(clusterState.$peers) { peers in
//                    updateDevicesFromCluster(peers)
//                    
//                    if areNodesFound.b {
//                        scheduleGraphRebuild()
//                    }
//                }
                .onReceive(clusterState.$peers) { peers in
                    if peers.isEmpty {
                        let discoveryDevices = discoveryService.devices.map { device in
                            DeviceInfo(
                                tbConnections: "",
                                ifaceMap: "",
                                deviceName: device.name.replacingOccurrences(of: "Cluster Setup Assistant - ", with: ""),
                                modelName: "Mac",
                                hostname: device.name,
                                chipName: "Apple Silicon",
                                unifiedMemory: "",
                                macOSVersion: "" 
                            )
                        }
                        devices.devices = discoveryDevices
                        print("[DEBUG] Using discovery devices:", discoveryDevices.map { $0.deviceName })
                    } else {
                        updateDevicesFromCluster(peers)
                    }

                    if areNodesFound.b {
                        scheduleGraphRebuild()
                    }
                }

                let nodeCount = max(devices.devices.count, clusterState.totalPeers)
                
                if clusterState.continuePressedByNode != nil &&
                   clusterState.continuePressedByNode != clusterState.localNodeID {
                    Text("Another device is setting up the cluster…")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                }

                HStack {
                    // back button graph to discovery
                    if showMain {
                        if areNodesFound.b {
                            Button {
                                navigationManager.navigateToLaunch = false
                                navigationManager.navigateToGraph = false
                                navigateToLaunch = false
                                navigateToGraph = false
                                areNodesFound.b = false
                            } label: {
                                HStack {
                                    Image(systemName: "chevron.left")
                                    Text("Back")
                                }
                                .frame(width: 100, height: 25)
                            }
                            .controlSize(.large)
                            .foregroundColor(.blue)
                        }
                        
                        // quit
                        Button {
                            navigationManager.navigateToLaunch = false
                            navigationManager.navigateToGraph = false
                            navigateToLaunch = false
                            navigateToGraph = false

                            if !areNodesFound.b {
                                NSApp.terminate(nil)
                            } else {
                                dismissWindow(id: "setup")
                            }
                        } label: {
                            Text(!areNodesFound.b ? "Quit" : "Later")
                                .frame(width: 100, height: 25)
                        }
                        .controlSize(.large)
                        
                        Button {
                            guard canContinue else { return }
                            
                            handleContinuePressed()
                            handleGraphContinuePressed()
                            
                            if !areNodesFound.b {
                                startLeader()
                                areNodesFound.b = true
                                buildGraphAndContinue()
                                return
                            }
                            
                            let nodeCount = max(devices.devices.count, clusterState.totalPeers)
                            startLeader()
                            
                            if nodeCount <= 1 {
                                navigateToLaunch = true
                                return
                            }
                            
                            buildGraphAndContinue()
                            if let graph = graphState.graph {
                                navigateToLaunch = isRingTopology(graph: graph, nodeCount: graph.nodes.count)
                            } else {
                                navigateToLaunch = false
                            }
                            
                        } label: {
                            Text("Continue")
                                .frame(width: 100, height: 25)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!canContinue)
                        .opacity(canContinue ? 1.0 : 0.5)
                    }
                }
                .frame(height: 80)
                    
                
            }
            .navigationDestination(isPresented: $navigateToLaunch) {
                if clusterState.continuePressedByNode == clusterState.localNodeID {
                    LaunchView()
                        .onAppear{
                            handleLaunchContinuePressed()
                        }
                } else {
                    PeerLaunchView()
                }

            }
        }
        .onChange(of: navigationManager.navigateToLaunch) { oldValue, newValue in
            print("[DiscoveryView] navigateToLaunch changed to: \(newValue), isLeader: \(clusterState.isLeader)")
            if newValue {
                navigateToLaunch = true
                print("navigating to: PeerLaunchView")
            } else {
                navigateToLaunch = false
            }
        }
        .onChange(of: navigationManager.navigateToGraph) { oldValue, newValue in
            print("[DiscoveryView] navigateToGraph changed to: \(newValue), isLeader: \(clusterState.isLeader)")
            if newValue {
                navigateToGraph = true
            } else {
                navigateToGraph = false
            }
        }
        .sheet(isPresented: $firstLaunch) {
            IntroView(show: $firstLaunch)
        }
        .alert("Cluster Setup Error", isPresented: $errorState.showError) {
            Button("Ok", role: .cancel) { }
        } message: {
            Text(errorState.errorMessage ?? "Unknown error occurred")
        }
        .onDisappear {
            navigationManager.navigateToLaunch = false
            navigationManager.navigateToGraph = false
            navigateToLaunch = false
            navigateToGraph = false
        }
    }
    
    func startLeader() {
        guard !ClusterState.shared.isConnectedAsPeer else {
            print("[DiscoveryView] Already a peer — skipping startLeader")
            return
        }
        guard leaderholder.leader == nil else {
            print("[DiscoveryView] Leader already exists — skipping")
            return
        }

        let newLeader = ClusterLeader(nodeID: localNodeID, devices: devices)
        leaderholder.leader = newLeader
        discoveryService.leader = newLeader

        discoveryService.becomeLeader(
            onConnection: { connection in
                newLeader.handleIncomingConnection(connection)
            },
            onReady: {
                newLeader.start()
                newLeader.name = Host.current().localizedName ?? "This Mac"
            }
        )
    }
    
    private func buildGraphAndContinue() {
        do {
            let peers = ClusterState.shared.peers
            print("[GraphRebuild] peers count:", peers.count)
            for p in peers {
                let id = p["node_id"] as? String ?? "?"
                let tbPorts = p["tb_ports"] as? [[String: Any]] ?? []
                let connectedCount = tbPorts.filter { $0["connectedToUUID"] as? String != nil }.count
                print("[GraphRebuild] peer \(id): \(tbPorts.count) tb_ports, \(connectedCount) connected")
            }
            
            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
            let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)
            
            let newGraph = try FinalGraph.buildGraph(nodes: nodes, tbHosts: tbHosts)


            if frozenNodeOrder == nil {
                frozenNodeOrder = newGraph.nodes.map { $0.hostUUID }
            }

            if let order = frozenNodeOrder {


                let reorderedNodes: [HostInfo] = order.compactMap { uuid in
                    newGraph.nodes.first { $0.hostUUID == uuid }
                }

                var indexMap: [String: Int] = [:]
                for (i, node) in reorderedNodes.enumerated() {
                    indexMap[node.hostUUID] = i
                }

                let reorderedEdges: [GraphEdge] = newGraph.edges.compactMap { edge in
                    let fromUUID = newGraph.nodes[edge.from].hostUUID
                    let toUUID   = newGraph.nodes[edge.to].hostUUID

                    guard let newFrom = indexMap[fromUUID],
                          let newTo   = indexMap[toUUID] else { return nil }

                    return GraphEdge(
                        from: newFrom,
                        to: newTo,
                        weight: edge.weight,
                        type: edge.type
                    )
                }

                let updatedGraph = GraphModel(
                    nodes: reorderedNodes,
                    matrix: newGraph.matrix,
                    edges: reorderedEdges,
                    ipAssignments: newGraph.ipAssignments
                )

                GraphState.shared.update(graph: updatedGraph)
            }
            
        } catch {
            GraphState.shared.fail(error)
        }
    }
    
    func scheduleGraphRebuild() {
        print("[DiscoveryView] scheduleGraphRebuild() called")
        graphRebuildWorkItem?.cancel()
        
        let item = DispatchWorkItem {
            buildGraphAndContinue()
        }
        graphRebuildWorkItem = item
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }
    
    private func ConvertGraph(size: CGSize, graph: GraphModel) -> Graph {
        
        let graphNodes = graph.nodes
        let nodeCount = graphNodes.count
        
        let centerX = size.width / 2
        let centerY = size.height / 2
        
        let horizontalSpacing = size.width * 0.3
        let verticalSpacing = size.height * 0.55
        
        func rowXs(items: Int) -> [CGFloat] {
            let totalWidth = CGFloat(items - 1) * horizontalSpacing
            let startX = centerX - totalWidth / 2
            return (0..<items).map {
                startX + CGFloat($0) * horizontalSpacing
            }
        }
        
        var points: [CGPoint] = []
        
        switch nodeCount {
        case 1:
            points = [CGPoint(x: centerX, y: centerY)]
            
        case 2:
            let xs = rowXs(items: 2)
            points = xs.map { CGPoint(x: $0, y: centerY) }

        case 3:
            let topY = centerY - verticalSpacing / 2
            let bottomY = centerY + verticalSpacing / 2
            let leftX = centerX - horizontalSpacing / 2
            let rightX = centerX + horizontalSpacing / 2

            // Triangle: top center, bottom-left, bottom-right
            points = [
                CGPoint(x: centerX, y: topY),
                CGPoint(x: leftX, y: bottomY),
                CGPoint(x: rightX, y: bottomY)
            ]
            
        case let n where n % 2 == 0:
            let columns = n / 2
            let xs = rowXs(items: columns)
            
            let topY = centerY - verticalSpacing / 2
            let bottomY = centerY + verticalSpacing / 2
            
            points =
            xs.map { CGPoint(x: $0, y: topY) } +
            xs.reversed().map { CGPoint(x: $0, y: bottomY) }
            
        default:
            let topCount = nodeCount / 2
            let bottomCount = topCount + 1
            
            let topY = centerY - verticalSpacing / 2
            let bottomY = centerY + verticalSpacing / 2
            
            let topXs = rowXs(items: topCount)
            let bottomXs = rowXs(items: bottomCount)
            
            points =
            topXs.map { CGPoint(x: $0, y: topY) } +
            bottomXs.reversed().map { CGPoint(x: $0, y: bottomY) }
        }
        
        let circleSize = CGSize(width: 100, height: 120)
        
        var nodes: [Node] = []
        var edges: [Edge] = []
        
        for (index, gNode) in graphNodes.enumerated() {
            
            guard index < points.count else { continue }
            
            let pos = points[index]
            
            let circleFrame = CGRect(
                origin: CGPoint(x: pos.x - circleSize.width / 2,
                                y: pos.y - circleSize.height / 2),
                size: circleSize
            )
            
            let newNode = Node(
                index: index,
                hostUUID: UUID(uuidString: gNode.hostUUID) ?? UUID(),
                ip: gNode.ip,
                name: gNode.deviceName,
                modelName: gNode.modelName,
                wifiConnected: false,
                wifiMAC: "",
                wifiSSID: "",
                frame: circleFrame
            )
            
            nodes.append(newNode)
        }
        
        for edge in graph.edges {
            
            guard edge.from < nodes.count,
                  edge.to < nodes.count else { continue }
            
            let sourceNode = nodes[edge.from]
            let destNode = nodes[edge.to]
            
            edges.append(
                Edge(
                    source: sourceNode.id,
                    destination: destNode.id,
                    type: edge.type,
                    weight: edge.weight
                )
            )
        }
        
        return Graph(nodes: nodes, edges: edges)
    }
}

struct DiscoveredDevicesView: View {
    @Environment(Devices.self) private var devices
    @State private var selectedIndex: Int? = 0
    
    private let itemWidth: CGFloat = 150
    
    private func calculateOffset(for idx: Int) -> CGFloat {
        guard let selected = selectedIndex else { return 0 }
        if idx < selected {
            return -itemWidth/2
        } else if idx > selected {
            return itemWidth/2
        } else {
            return 0
        }
    }
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 25) {
                ForEach(Array(devices.devices.enumerated()), id: \.offset) { idx, d in
                    VStack(spacing: 10) {
                        DeviceItem(
                            modelName: d.modelName,
                            chipName: d.chipName,
                            unifiedMemory: d.unifiedMemory,
                            isExpanded: selectedIndex == idx
                        )
                        .id(idx)
                        .onTapGesture {
                            withAnimation {
                                selectedIndex = idx
                            }
                        }
                        Text(d.deviceName)
                            .frame(width: itemWidth)
                            .font(.system(size: 11 * 1.2))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .animation(.easeInOut(duration: 0.25), value: selectedIndex == idx)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 350, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $selectedIndex, anchor: .center)
        .frame(width: 950)
        //        .onChange(of: devices.count) { oldCount, newCount in
        //            if newCount > oldCount {
        //                withAnimation {
        //                    selectedIndex = newCount - 1
        //                }
        //            }
        //        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.3),
                    .init(color: .black, location: 0.7),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
    }
}



struct PeerGraphView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Devices.self) private var devices
    @Environment(LeaderHolder.self) private var leaderholder
    @Environment(PythonEnvironment.self) private var pythonEnvironment: PythonEnvironment
    
    @ObservedObject private var clusterState = ClusterState.shared
    @ObservedObject private var graphState = GraphState.shared
    
    var body: some View {
        VStack {
            Spacer()
            
            HStack {
                Spacer()
                
                VStack(spacing: 30) {
                    Text("Setting Up a Mac Cluster")
                        .font(.largeTitle)
                        .bold()
                    
                    DiscoveredDevicesView()
                        .frame(height: 220)
                    
                    if pythonEnvironment.installations.isEmpty {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("There are no Python interpreters available on this device.")
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.red)
                    } else if !pythonEnvironment.hasMLXAvailable {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("MLX is not installed on any Python interpreters.")
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.red)
                    }
                    
                    HStack(spacing: 20) {
                        Image(systemName: "chart.xyaxis.line")
                            .foregroundColor(.blue)
                            .font(.system(size: 44))
                            .symbolEffect(.pulse)
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Confirm cluster topology to continue.")
                                .font(.title2)
                                .bold()
                            
                            if let graph = graphState.graph {
                                Text("\(graph.nodes.count) nodes detected")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 700)
                
                Spacer()
                    .frame(width: 125)
            }
            
            Spacer()
            
            Text("To add a device to the Mac Cluster, make sure it is powered on, running macOS 26.2 or later, with Wi-Fi enabled, and has this app opened.")
                .multilineTextAlignment(.center)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 500)
                .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
    }
}

struct PeerLaunchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Devices.self) private var devices
    @Environment(LeaderHolder.self) private var leaderholder
    @Environment(PythonEnvironment.self) private var pythonEnvironment: PythonEnvironment
    @Environment(NavigationManager.self) private var navigationManager: NavigationManager
    
    @ObservedObject private var clusterState = ClusterState.shared
    @ObservedObject private var graphState = GraphState.shared
    
    var body: some View {
        VStack {
            Spacer()
            
            HStack {
                Spacer()
                
                VStack(spacing: 30) {
                    Text("Mac Cluster Ready")
                        .font(.largeTitle)
                        .bold()
                    
                    DiscoveredDevicesView()
                        .frame(height: 220)
                    
                    if pythonEnvironment.installations.isEmpty {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("There are no Python interpreters available on this device.")
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.red)
                    } else if !pythonEnvironment.hasMLXAvailable {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("MLX is not installed on any Python interpreters.")
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.red)
                    }
                    
                    HStack(spacing: 20) {
                        Image(systemName: "checkmark.circle")
                            .foregroundColor(.blue)
                            .font(.system(size: 44))
                            .symbolEffect(.pulse)
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Cluster Ready to Launch")
                                .font(.title2)
                                .bold()
                            
                            if let graph = graphState.graph {
                                Text("\(graph.nodes.count) nodes in cluster")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 700)
                
                Spacer()
                    .frame(width: 125)
            }
            
            Spacer()
                .frame(height: 100)
            
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .onDisappear {
            navigationManager.navigateToLaunch = false
        }
    }
}
