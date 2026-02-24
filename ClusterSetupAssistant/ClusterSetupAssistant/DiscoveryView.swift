//
//  IntroView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is the main screen for node discovery and where everything dynamic happens.
//  All events and popups are scripted and activated via buttons for now. 
//

import SwiftUI
import Network

struct StageItem<Content: View>: View {
    let scrollMidX: CGFloat
    let content: Content
    
    init(scrollMidX: CGFloat, @ViewBuilder content: () -> Content) {
        self.scrollMidX = scrollMidX
        self.content = content()
    }
    
    var body: some View {
        GeometryReader { geo in
            let itemMidX = geo.frame(in: .global).midX
            let distance = itemMidX - scrollMidX
            
            let smooth = sin(min(abs(distance) / 320, 1) * .pi / 2)
            let scale: CGFloat = 1 - smooth * 0.25
            let yOffset: CGFloat = smooth * 22
            
            content
                .scrollTransition(.animated, axis: .horizontal) { view, phase in
                    view
                        .scaleEffect(phase.isIdentity ? 1.0 : scale)
                        .offset(y: phase.isIdentity ? 0 : yOffset)
                        .opacity(phase.isIdentity ? 1.0 : 1 - Double(smooth) * 0.25)
                }
        }
        .frame(width: 120)
    }
}

// old version
struct OldGraphView: View {
    let nodes: [DeviceInfo]
    let showEdges: Bool
    
    private func positions(in size: CGSize) -> [DeviceInfo.ID: CGPoint] {
        let count = nodes.count
        
        guard count > 0 else { return [:] }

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

        switch count {
            case 1:
                points = [
                    CGPoint(x: centerX, y: centerY)
                ]

            case 2, 3:
                let xs = rowXs(items: count)
                points = xs.map {
                    CGPoint(x: $0, y: centerY)
                }

            case let n where n % 2 == 0:
                let columns = n / 2
                let xs = rowXs(items: columns)

                let topY = centerY - verticalSpacing / 2
                let bottomY = centerY + verticalSpacing / 2

                points =
                    xs.map { CGPoint(x: $0, y: topY) } +
                    xs.reversed().map { CGPoint(x: $0, y: bottomY) }
            default:
                let topCount = count / 2
                let bottomCount = topCount + 1

                let topY = centerY - verticalSpacing / 2
                let bottomY = centerY + verticalSpacing / 2

                let topXs = rowXs(items: topCount)
                let bottomXs = rowXs(items: bottomCount)

                points =
                    topXs.map { CGPoint(x: $0, y: topY) } +
                    bottomXs.reversed().map { CGPoint(x: $0, y: bottomY) }
        }

        return Dictionary(
            uniqueKeysWithValues: zip(nodes.map(\.id), points)
        )
    }

    // Filler, edge will be passed in later?
//    private func edges() -> [(DeviceInfo, DeviceInfo)] {
//        guard nodes.count > 1 else { return [] }
//        return zip(nodes, nodes.dropFirst()).map { ($0, $1) }
//    }
    private func edges() -> [(DeviceInfo, DeviceInfo)] {
        guard showEdges, nodes.count > 1 else { return [] }
        return zip(nodes, nodes.dropFirst()).map { ($0, $1) }
    }

    var body: some View {
        GeometryReader { geo in
            let pos = positions(in: geo.size)

            ZStack {
                ForEach(edges().indices, id: \.self) { i in
                    let edge = edges()[i]

                    if let start = pos[edge.0.id],
                       let end = pos[edge.1.id] {

                        Path { path in
                            path.move(to: start)

                            let control1 = CGPoint(x: start.x + 100, y: start.y)
                            let control2 = CGPoint(x: end.x + 100, y: end.y)

                            path.addCurve(to: end, control1: control1, control2: control2)
                        }
                        .stroke(.blue, lineWidth: 2)
                        .opacity(0.5)
                    }
                }

//                HStack {
//                    if let start = pos[nodes[nodes.count - 1].id],
//                       let end = pos[nodes[0].id] {
//                            Path { path in
//                            path.move(to: start)
//
//                            let control1 = CGPoint(x: start.x - 100, y: start.y)
//                            let control2 = CGPoint(x: end.x - 100, y: end.y)
//
//                            path.addCurve(to: end, control1: control1, control2: control2)
//                            }
//                            .stroke(.blue, lineWidth: 2)
//                            .opacity(0.5)
//                    }
//                }
                
                // UNCOMMENT HSTACK ABOVE IF NO WORK AND DELETE THIS BLOW
                // only draw closing ring edge if Thunderbolt connections exist
                if showEdges {
                    if nodes.count > 1,
                       let start = pos[nodes[nodes.count - 1].id],
                       let end = pos[nodes[0].id] {

                        Path { path in
                            path.move(to: start)

                            let control1 = CGPoint(x: start.x - 100, y: start.y)
                            let control2 = CGPoint(x: end.x - 100, y: end.y)

                            path.addCurve(to: end, control1: control1, control2: control2)
                        }
                        .stroke(.blue, lineWidth: 2)
                        .opacity(0.5)
                    }
                }
                // DELETE IF NO WORK

                ForEach(nodes) { (node: DeviceInfo) in
                    if let point = pos[node.id] {
                        // Pass in actual item
                            DeviceItem(
                                modelName: node.modelName,
                                chipName: node.chipName,
                                unifiedMemory: node.unifiedMemory
                            )
                            .position(point)
                        Text(node.deviceName)
                            .font(.system(size: 11 * 1.2))
                            .position(CGPoint(x: point.x, y: point.y + 90))
                    }
                }
            }
        }
    }
}

struct DiscoveryView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(Devices.self) var devices
    @Environment(LeaderHolder.self) private var leaderholder

    @StateObject private var clusterState = ClusterState.shared
    @StateObject private var graphState = GraphState.shared
    
    // DELETE IF DOESN'T WORK
    // for rebuilding graph when peer info updates
    @State private var graphRebuildWorkItem: DispatchWorkItem?
    // DELETE IF DOESN'T WORK


//    @State var areNodesFound: Bool = false
    @Environment(AreNodesFound.self) private var areNodesFound

    let colors: [Color] = [.blue, .purple, .teal, .green]
    
    @State var selectedIndex: Int? = nil
    @State private var navigateToLaunch = false

    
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

        DispatchQueue.main.async {

            // Always rebuild from cluster state
            devices.devices = peers.compactMap { peer in
                // hostname is the only thing we rlly need to keep the node in the UI
                guard let hostname = peer["hostname"] as? String else { return nil }

                // allow these to be empty so unplugged TB still shows in UI, and graph rebuild can correctly produce 0 edges
                let tb = (peer["tbConnections"] as? String) ?? ""
                let iface = (peer["ifaceMap"] as? String) ?? ""

                return DeviceInfo(
                    tbConnections: tb,
                    ifaceMap: iface,
                    deviceName: peer["device_name"] as? String ?? "",
                    modelName: peer["model_name"] as? String ?? "",
                    hostname: hostname,
                    chipName: peer["chip_name"] as? String ?? "",
                    unifiedMemory: peer["unified_memory"] as? String ?? ""
                )
            }
//            devices.devices = peers.compactMap { peer in
//                guard let hostname = peer["hostname"] as? String else { return nil }
////                guard let ss = peer["tbConnections"] as? String else { return nil }
////                guard let a = peer["ifaceMap"] as? String else { return nil }
//                guard let ss = peer["tbConnections"] as? String, !ss.isEmpty else { return nil }
//                guard let a = peer["ifaceMap"] as? String, !a.isEmpty else { return nil }
//
//                return DeviceInfo(
//                    tbConnections: ss,
//                    ifaceMap: a,
//                    deviceName: peer["device_name"] as? String ?? "",
//                    modelName: peer["model_name"] as? String ?? "",
//                    hostname: hostname,
//                    chipName: peer["chip_name"] as? String ?? "",
//                    unifiedMemory: peer["unified_memory"] as? String ?? ""
//
//                )
//            }
//
//            print("UI rebuilt device list:", devices.devices.map { $0.hostname })

        }
    }

    
    // Whether the user has oppened the app before. Hardcoded for now.
    @State var firstLaunch: Bool = true

    // For error handling and popup
    @State private var errorState = ErrorState.shared
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack{
                    if !areNodesFound.b {
                        Spacer()
                            .frame(height: 45)

                        Text("Setting Up a Mac Cluster")
                            .font(.largeTitle)
                            .bold()
                            .frame(height: 30)
                        //                    .background(.blue)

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
                    }
                    else {
                            VStack(spacing: 0) {
                                
                                if let graph = graphState.graph {
                                    let hasConnections = !graph.edges.isEmpty
                                    GeometryReader { geo in
                                        //                                OldGraphView(nodes: devices.devices, showEdges: hasConnections)
                                        //                                    .frame(width: 600, height: 360)
                                        
                                        let UIGraph = ConvertGraph(size: geo.size, devices: devices.devices, graph: graph)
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
                                        //                                Text(
                                        //                                    hasConnections
                                        //                                    ? "Ring Topology Detected"
                                        //                                    : "No Thunderbolt connections detected.\nConnect Thunderbolt cable(s), then click Continue to rescan."
                                        //                                )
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
                    // check if graph state is correct
                    .onChange(of: areNodesFound.b) { oldValue, newValue in
                        if newValue {
//                            print("Nodes found, building graph")
                            buildGraphAndContinue()
                        }
                    }
//                    .onReceive(graphState.$graph) { graph in
//                        print("View observed Graph change")
//                        if let g = graph {
//                            print("Nodes:", g.nodes.count)
//                            print("Edges:", g.edges.count)
//                        }
//                    }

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
                
                    // comment this out to use sample nodes
                    .onReceive(clusterState.$peers) { peers in
                        updateDevicesFromCluster(peers)
                        
                        // DELETE IF THIS DOESN'T WORK
                        // If we’re already on the graph screen, rebuild graph when peer info changes
                        if areNodesFound.b {
                            scheduleGraphRebuild()
                        }
                        // DELETE IT THIS DOESN'T WORK
                    }

                HStack {
                    Button {
                        dismissWindow(id: "setup")
//                        WaitingView()
//                            .navigationBarBackButtonHidden(true)
                    } label: {
                        Text(!areNodesFound.b
                             ? "Quit"
                             : "Later"
                        )
                            .frame(width: 100, height: 25)
                    }
                    .controlSize(.large)

//                    Button {
//                        if !areNodesFound.b {
//                            // First press → show graph
//                            areNodesFound.b = true
//                        } else {
//                            // Second press → navigate to launch screen
//                            navigateToLaunch = true
//                        }
//                    } label: {
//                        Text(!areNodesFound.b
//                             ? "Continue"
//                             : "Continue"
//                        )
//                            .frame(width: 100, height: 25)
//                    }
//                        .buttonStyle(.borderedProminent)
//                        .controlSize(.large)
                    
                    // DELETE THIS BLOCK + UNCOMMENT BLOCK ABOVE IF IT DOESN'T WORK
                    Button {
                        if !areNodesFound.b {
                            areNodesFound.b = true
                            buildGraphAndContinue()
                            return
                        }

                        // We are on graph screen
                        let nodeCount = devices.devices.count

                        if nodeCount <= 1 {
                            // allow single-node testing
                            navigateToLaunch = true
                            return
                        }

                        // 2+ devices: always rescan first (catches TB unplug even if graph is stale)
                        buildGraphAndContinue()

                        // decide whether to proceed after graph state updates
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            let edgesEmpty = (graphState.graph?.edges.isEmpty ?? true)

                            if edgesEmpty {
                                // stay here; red warning will show
                                navigateToLaunch = false
                            } else {
                                // TB connections exist, proceed
                                navigateToLaunch = true
                            }
                        }
                    } label: {
                        Text("Continue")
                            .frame(width: 100, height: 25)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    // DELETE THIS BLOCK IF NO WOKR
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
    
    private func buildGraphAndContinue() {
        do {
            let peers = ClusterState.shared.peers
            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)

            var tbHosts: [TBHost] = []
            let decoder = JSONDecoder()

            for device in devices.devices {
                // iface map can be empty; that's ok
                let ifaceMap = parse_hardware_ports(ports_string: device.ifaceMap)

                // if tbConnections is empty OR decode fails -> treat as "no TB ports"
                guard !device.tbConnections.isEmpty,
                      let data = device.tbConnections.data(using: .utf8),
                      let root = try? decoder.decode(ThunderboltRoot.self, from: data)
                else {
                    tbHosts.append(TBHost(hostUUID: device.hostname, ports: []))
                    continue
                }

                var ports: [TBPort] = []
                
                for t in root.SPThunderboltDataType {
                    guard let uuid = t.domain_uuid_key else { continue }
                    let tag = t.receptacle_1_tag.receptacle_id_key

                    let connectedItems = t._items?.filter { !$0.domain_uuid_key.isEmpty } ?? []
                    let connectedTo = connectedItems.first?.domain_uuid_key

                    guard let iface = ifaceMap["Thunderbolt \(tag)"] else { continue }

                    ports.append(TBPort(interface: iface, portUUID: uuid, connectedToUUID: connectedTo))
                }

                tbHosts.append(TBHost(hostUUID: device.hostname, ports: ports))
//                var hostNameForTB = device.hostname  // fallback identifier
//
//                for t in root.SPThunderboltDataType {
//                    // keep your existing naming if you want, but use device.hostname as a safe fallback
//                    hostNameForTB = t.device_name_key.isEmpty ? device.hostname : t.device_name_key
//
//                    guard let uuid = t.domain_uuid_key else { continue }
//                    let tag = t.receptacle_1_tag.receptacle_id_key
//
//                    let connectedItems = t._items?.filter { !$0.domain_uuid_key.isEmpty } ?? []
//                    let connectedTo = connectedItems.first?.domain_uuid_key
//
//                    guard let iface = ifaceMap["Thunderbolt \(tag)"] else { continue }
//
//                    ports.append(TBPort(interface: iface, portUUID: uuid, connectedToUUID: connectedTo))
//                }
//
//                tbHosts.append(TBHost(hostUUID: hostNameForTB, ports: ports))
            }
            
            let graph = try FinalGraph.buildGraph(nodes: nodes, tbHosts: tbHosts)
            GraphState.shared.update(graph: graph)

        } catch {
            GraphState.shared.fail(error)
        }
    }
    
//    private func buildGraphAndContinue() {
//        do {
//            let peers = ClusterState.shared.peers
//
//            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
//            var tbHosts: [TBHost] = []
//
//
//            
//            var thunderbolt_connections: [ThunderboltRoot] = []
//            var interface_maps: [[String : String]] = []
//            var hosts: [Host_] = []
//            
//            let decoder = JSONDecoder()
//
//            for (idx, device) in devices.devices.enumerated() {
//                do {
//                    let root = try decoder.decode(ThunderboltRoot.self, from: Data(device.tbConnections.utf8))
//                    thunderbolt_connections.append(root)
//                } catch {
//                    print(error)
//                    break
//                }
//                interface_maps.append(parse_hardware_ports(ports_string: device.ifaceMap))
//
//                hosts.append(Host_(rank: idx, ssh_hostname: "\(idx)", ports: ["35.9.22.8\(idx)"]))
//            }
//
//            
//            for (c, iface_map) in zip(thunderbolt_connections, interface_maps) {
//                var name: String = ""
//                var ports: [TBPort] = []
//
//                for t in c.SPThunderboltDataType {
//                    guard let uuid = t.domain_uuid_key else {
//                        continue
//                    }
//
//                    name = t.device_name_key
//                    let tag = t.receptacle_1_tag.receptacle_id_key
//
//                    let connectedItems = t._items?.filter { !$0.domain_uuid_key.isEmpty } ?? []
//                    let connectedTo = connectedItems.first?.domain_uuid_key
//
//
//                    guard let iface: String = iface_map["Thunderbolt \(tag)"] else {
//                        continue
//                    }
//
//                    ports.append(TBPort(interface: iface, portUUID: uuid, connectedToUUID: connectedTo))
//                }
//                // GOTTA DO SORT STUFF
//                tbHosts.append(TBHost(hostUUID: name, ports: ports))
//            }
//            print("paul", tbHosts)
//            
//            let graph = try FinalGraph.buildGraph(
//                nodes: nodes,
//                tbHosts: tbHosts
//            )
//
//            GraphState.shared.update(graph: graph)
//            //showGraph = true
//
//        } catch {
//            GraphState.shared.fail(error)
//            //showGraph = true
//        }
//    }
    
    // DELETE IF NO WORK
    // rebuild graph when peers update (debounced so it’s not rebuilding constantly)
    private func scheduleGraphRebuild() {
        graphRebuildWorkItem?.cancel()

        let item = DispatchWorkItem {
            buildGraphAndContinue()
        }
        graphRebuildWorkItem = item

        // debounce a bit so we don’t rebuild on every tiny update
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }
    // DELETE IF NO WORK
    
    // convert to graph using device info
    private func ConvertGraph(size: CGSize, devices: [DeviceInfo], graph: GraphModel) -> Graph {
        let nodeCount = devices.count
        
        let centerX = size.width / 2
        let centerY = size.height / 2
        
        let horizontalSpacing = size.width * 0.3
        let verticalSpacing = size.height * 0.55
        
        @StateObject var graphState = GraphState.shared
        
        func rowXs(items: Int) -> [CGFloat] {
            let totalWidth = CGFloat(items - 1) * horizontalSpacing
            let startX = centerX - totalWidth / 2
            return (0..<items).map {
                startX + CGFloat($0) * horizontalSpacing
            }
        }
        
        // for reading tbconnections json
        func decodeThunderbolt(_ jsonString: String) -> ThunderboltRoot? {
            guard let data = jsonString.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(ThunderboltRoot.self, from: data)
        }

        var points: [CGPoint] = []

        switch nodeCount {
            case 1:
                points = [
                    CGPoint(x: centerX, y: centerY)
                ]

            case 2, 3:
                let xs = rowXs(items: nodeCount)
                points = xs.map {
                    CGPoint(x: $0, y: centerY)
                }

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

        // come up with a better solution for this
        // only works with mac studio image
        let scale = 0.16
        let nodeSize = CGSize(
            width: size.width * scale,
            height: size.width * (scale/2)
        )

        var nodes: [Node] = []
        var edges: [Edge] = []
        
        // add nodes
        for (index, device) in devices.enumerated() {
            let pos = points[index]
            
            let circleSize = CGSize(width: 100, height: 120)
            
            let circleFrame = CGRect(
                origin: CGPoint(x: pos.x - circleSize.width/2, y: pos.y - circleSize.height/2),
                size: circleSize
            )
                
            let newNode = Node(
                index: index,
                hostUUID: device.id,
                ip: "",
                name: device.hostname,
                modelName: device.modelName,
                wifiConnected: false,
                wifiMAC: "",
                wifiSSID: "",
                frame: circleFrame
            )
            nodes.append(newNode)
        }
        
//        for (index, node) in graph.nodes.enumerated() {
//            let pos = points[index]
//            
//            let newNode = Node(
//                        index: index,
//                        hostUUID: UUID(uuidString: node.hostUUID) ?? UUID(),
//                        ip: node.ip,
//                        name: node.name,
//                        wifiConnected: node.wifiConnected ?? false,
//                        wifiMAC: node.wifiMAC,
//                        wifiSSID: node.wifiSSID,
//                        frame: CGRect(
//                            origin: CGPoint(x: pos.x - nodeSize.width / 2, y: pos.y - nodeSize.height / 2),
//                            size: nodeSize
//                        )
//                    )
//
//        }
        
        for edge in graph.edges {
                let sourceNode = nodes[edge.from]
                let destNode = nodes[edge.to]
                let newEdge = Edge(source: sourceNode.id, destination: destNode.id, type: edge.type, weight: edge.weight)
                
                edges.append(newEdge)
            }

        
        

        
        // fake edge between 1st and 2nd nodes
//        if nodeCount >= 2{
//            let newEdge = Edge(
//                id: nodes[0].id,
//                source: nodes[0].id,
//                destination: nodes[1].id,
//                type: "thunderbolt",
//                weight: 1)
//            
//            edges.append(newEdge)
//        }
        
        let result = Graph(nodes:nodes, edges: edges)
        
        return result
        
    }
    
    
}
    
func getEdges(devices: [DeviceInfo]) -> [[Int]] {
    var thunderbolt_connections: [ThunderboltRoot] = []
    var interface_maps: [[String : String]] = []

    let decoder = JSONDecoder()

    for (idx, device) in devices.enumerated() {
        do {
            let root = try decoder.decode(ThunderboltRoot.self, from: Data(device.tbConnections.utf8))
            thunderbolt_connections.append(root)
        } catch {
            print(error)
            break
        }
        interface_maps.append(parse_hardware_ports(ports_string: device.ifaceMap))
    }

    let (tb_hosts, uuid_reverse_index) = extract_connectivity(thunderbolt_connections: thunderbolt_connections, interface_maps: interface_maps)

    let connectivity = makeConnectivityMatrix(tbHosts: tb_hosts, uuidReverseIndex: uuid_reverse_index)

    return connectivity
}
    
    
struct DiscoveredDevicesView : View {
    @Environment(Devices.self) private var devices
    @Binding var selectedIndex: Int?
    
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
    
    var body: some View {
        GeometryReader { scrollGeo in
            let scrollMidX = scrollGeo.frame(in: .global).midX

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 60) {
                    ForEach(Array(devices.devices.enumerated()), id: \.offset) {idx, d in
                        StageItem(scrollMidX: scrollMidX) {
                            VStack(spacing: 10) {
                                DeviceItem(
                                    modelName: d.modelName,
                                    chipName: d.chipName,
                                    unifiedMemory: d.unifiedMemory,
                                    isExpanded: selectedIndex == idx
                                )
                                    .onTapGesture {
                                        if selectedIndex == idx {
                                            selectedIndex = nil
                                        } else {
                                            selectedIndex = idx
                                        }
                                    }
                                Text(d.deviceName)
                                    .font(.system(size: 11 * 1.2))
                            }

                        }
                        .offset(x: calculateOffset(for: idx))
                        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: selectedIndex)
                    }
                }
                .frame(height: 150 + 40 + 30 + 20)
                .padding(.horizontal, (scrollGeo.size.width / 2) - 60)
            }
        }

    }
}
