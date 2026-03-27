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

struct StageItem<Content: View>: View {
    let itemWidth: CGFloat
    let content: Content

    init(itemWidth: CGFloat, @ViewBuilder content: () -> Content) {
        self.itemWidth = itemWidth
        self.content = content()
    }

    var body: some View {
        content
            .frame(width: itemWidth)
            .scrollTransition(.interactive, axis: .horizontal) { view, phase in
                let smooth = sin(min(abs(phase.value), 1) * .pi / 2)
                return view
                    .scaleEffect(phase.isIdentity ? 1.0 : 1 - smooth * 0.25)
                    .offset(y: phase.isIdentity ? 0 : smooth * 22)
                    .opacity(phase.isIdentity ? 1.0 : 1 - smooth * 0.25)
            }
    }
}

struct DiscoveryView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(Devices.self) var devices
    @Environment(LeaderHolder.self) private var leaderholder
    @Environment(DiscoveryService.self) var discoveryService
    
    @ObservedObject private var clusterState = ClusterState.shared
    @ObservedObject private var graphState = GraphState.shared
    
    @State private var graphRebuildWorkItem: DispatchWorkItem?
    
    @Environment(AreNodesFound.self) private var areNodesFound
    
    let colors: [Color] = [.blue, .purple, .teal, .green]
    
    @State var selectedIndex: Int? = nil
    @State private var navigateToLaunch = false
    
    private var canContinue: Bool {
        if clusterState.isConnectedAsPeer { return clusterState.isLeader }
        return true
    }

    private func calculateOffset(for idx: Int) -> CGFloat {
        guard let selected = selectedIndex else { return 0 }
        if idx < selected {
            return -100
        } else if idx > selected {
            return 100
        } else {
            return 0
        }
    }
    
    private func updateDevicesFromCluster(_ peers: [[String: Any]]) {
        guard !peers.isEmpty else { return }
        DispatchQueue.main.async {
            let clusterMapped = peers.compactMap { peer -> DeviceInfo? in
                guard let hostname = peer["hostname"] as? String else { return nil }
                let macOSVersion = peer["macOS_version"] as? String ??
                                   peer["os_version"] as? String ?? "Unknown"
                return DeviceInfo(
                    tbConnections: (peer["tbConnections"] as? String) ?? "",
                    ifaceMap: (peer["ifaceMap"] as? String) ?? "",
                    deviceName: peer["device_name"] as? String ?? "",
                    modelName: peer["model_name"] as? String ?? "",
                    hostname: hostname,
                    chipName: peer["chip_name"] as? String ?? "",
                    unifiedMemory: peer["unified_memory"] as? String ?? "",
                    macOSVersion: macOSVersion
                )
            }
            var merged = devices.devices
            for device in clusterMapped {
                if let idx = merged.firstIndex(where: { $0.hostname == device.hostname }) {
                    merged[idx] = device
                } else {
                    merged.append(device)
                }
            }
            devices.devices = merged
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
                        DiscoveredDevicesView(selectedIndex: $selectedIndex)
                        
                        Spacer()
                            .frame(height: 30 - 20)
                        
                        Text("To add a device to the Mac Cluster, make sure it is powered on, running macOS 26.2 or later, with Bluetooth and Wi-Fi enabled, and has this app opened.")
                            .multilineTextAlignment(.center)
                            .frame(width: 350, height: 60)
                        
                        Spacer()
                            .frame(height: 40)
                    } else {
                        VStack(spacing: 0) {
                            if let graph = graphState.graph {
                                let hasConnections = !graph.edges.isEmpty
                                GeometryReader { geo in
                                    let UIGraph = ConvertGraph(size: geo.size, graph: graph)
                                    GraphView(graph: UIGraph)
                                }
                                Spacer().frame(height: 40)
                                
                                Text(
                                    hasConnections
                                    ? "Ring Topology Detected"
                                    : (devices.devices.count <= 1
                                       ? "No Thunderbolt connections detected.\nSingle-device mode is OK for testing — click Continue."
                                       : "No Thunderbolt connections detected.\nConnect Thunderbolt cable(s), then click Continue to rescan."
                                      )
                                )
                                .font(hasConnections ? .largeTitle : .title3)
                                .multilineTextAlignment(.center)
                                .foregroundColor(hasConnections ? .primary : .red)
                                .frame(height: 60)
                                .bold()
                                
                                Spacer().frame(height: 10)
                                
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
                    } else {
                        Text("Click continue to proceed with set up.")
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .transition(.opacity)
                    }
                }
                .frame(height: 10)
                .animation(.easeInOut(duration: 1), value: areNodesFound.b)
                .onReceive(clusterState.$peers) { peers in
                    updateDevicesFromCluster(peers)
                    
                    if areNodesFound.b {
                        scheduleGraphRebuild()
                    }
                }
                .onReceive(clusterState.$totalPeers) { _ in
                    // just triggers UI refresh when ACK updates totalPeers
                }
                
                .onChange(of: discoveryService.devices) { _, bonjourDevices in
                    guard !areNodesFound.b else { return }

                    let bonjourMapped = bonjourDevices.map { device in
                        DeviceInfo(
                            tbConnections: "",
                            ifaceMap: "",
                            deviceName: device.txt["dname"] ?? device.name,
                            modelName: device.txt["model"] ?? "",
                            hostname: device.name,
                            chipName: device.txt["chip"] ?? "",
                            unifiedMemory: device.txt["mem"] ?? "",
                            macOSVersion: ""
                        )
                    }

                    // Merge: keep existing entries, add any new ones, never remove self
                    var merged = devices.devices
                    for device in bonjourMapped {
                        if !merged.contains(where: { $0.hostname == device.hostname }) {
                            merged.append(device)
                        }
                    }
                    devices.devices = merged
                }
                
                .onAppear {
                    guard !areNodesFound.b else { return }
                    let self_device = DeviceInfo(
                        tbConnections: "",
                        ifaceMap: "",
                        deviceName: SystemInfo.deviceName,
                        modelName: SystemInfo.modelName,
                        hostname: SystemInfo.hostName,
                        chipName: SystemInfo.chipName,
                        unifiedMemory: SystemInfo.unifiedMemory,
                        macOSVersion: SystemInfo.operatingSystem
                    )
                    if !devices.devices.contains(where: { $0.hostname == self_device.hostname }) {
                        devices.devices.insert(self_device, at: 0)
                    }
                }

                let nodeCount = max(devices.devices.count, clusterState.totalPeers)
                
                // only show the warning when there are 2+ devices and we're not leader
                if nodeCount > 1 && !clusterState.isLeader {
                    Text("Continue launch process on other device")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                }

                HStack {
                    Button {
                        dismissWindow(id: "setup")
                    } label: {
                        Text(!areNodesFound.b ? "Quit" : "Later")
                            .frame(width: 100, height: 25)
                    }
                    .controlSize(.large)
                    
                    Button {
                        if !areNodesFound.b {
                            guard !clusterState.isConnectedAsPeer else {
                                print("[DiscoveryView] blocked Continue: already connected as peer")
                                return
                            }

                            discoveryService.becomeLeader(
                                onConnection: { connection in
                                    leaderholder.leader?.handleIncomingConnection(connection)
                                },
                                onReady: {
                                    leaderholder.leader?.start()
                                    leaderholder.leader?.name = Host.current().localizedName ?? "This Mac"
                                }
                            )

                            areNodesFound.b = true
                            buildGraphAndContinue()
                            return
                        }

                        let nodeCount = max(devices.devices.count, clusterState.totalPeers)

                        if nodeCount > 1 && !clusterState.isLeader {
                            print("[DiscoveryView] blocked Continue: not leader")
                            return
                        }

                        if nodeCount <= 1 {
                            navigateToLaunch = true
                            return
                        }

                        buildGraphAndContinue()
                        navigateToLaunch = !(graphState.graph?.edges.isEmpty ?? true)
                    } label: {
                        Text("Continue")
                            .frame(width: 100, height: 25)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canContinue)
                    .opacity(canContinue ? 1.0 : 0.5)
                }
                .frame(height: 80)
            }
            .navigationDestination(isPresented: $navigateToLaunch) {
                LaunchView()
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
    }
    
//    private func buildGraphAndContinue() {
//        do {
//            let peers = ClusterState.shared.peers
//            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
//            let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)
//            
//            let graph = try FinalGraph.buildGraph(nodes: nodes, tbHosts: tbHosts)
//            GraphState.shared.update(graph: graph)
//            
//        } catch {
//            GraphState.shared.fail(error)
//        }
//    }
    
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
            
            let graph = try FinalGraph.buildGraph(nodes: nodes, tbHosts: tbHosts)
            GraphState.shared.update(graph: graph)
            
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
    @Binding var selectedIndex: Int?
    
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
        GeometryReader { scrollGeo in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 36) {
                    ForEach(Array(devices.devices.enumerated()), id: \.offset) { idx, d in
                        StageItem(itemWidth: itemWidth) {
                            VStack(spacing: 10) {
                                DeviceItem(
                                    modelName: d.modelName,
                                    chipName: d.chipName,
                                    unifiedMemory: d.unifiedMemory,
                                    isExpanded: selectedIndex == idx
                                )
                                .onHover { _ in
                                    selectedIndex = selectedIndex == idx ? nil : idx
                                }
                                Text(d.deviceName)
                                    .frame(width: itemWidth)
                                    .font(.system(size: 11 * 1.2))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .offset(x: calculateOffset(for: idx))
                        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: selectedIndex)
                    }
                }
                .frame(height: 150 + 40 + 30 + 20)
                .padding(.horizontal, scrollGeo.size.width / 2 - itemWidth / 2)
            }
            .frame(maxWidth: .infinity)
            .defaultScrollAnchor(.center)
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
}
