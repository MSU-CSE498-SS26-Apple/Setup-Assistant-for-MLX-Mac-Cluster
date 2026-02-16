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
    private func edges() -> [(DeviceInfo, DeviceInfo)] {
        guard nodes.count > 1 else { return [] }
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

                HStack {
                    if let start = pos[nodes[nodes.count - 1].id],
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

                ForEach(nodes) { node in
                    if let point = pos[node.id] {
                        // Pass in actual item
                            DeviceItem(
                                name: node.name,
                                image: node.image,
                                gradientColors: [.teal, .pink]
                            )
                            .position(point)
                        Text(node.name)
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
    @Environment(Devices.self) private var devices
    @StateObject private var clusterState = ClusterState.shared
    @StateObject private var graphState = GraphState.shared


//    @State var areNodesFound: Bool = false
    @Environment(AreNodesFound.self) private var areNodesFound

//    var nodes: [DeviceInfo] = [
//        DeviceInfo(name: "Mac Studio", image: "mac-studio-2025"),
//        DeviceInfo(name: "Mac Studio 1", image: "mac-studio-2025"),
//        DeviceInfo(name: "Mac Studio 2", image: "mac-studio-2025"),
//        DeviceInfo(name: "Mac Studio 3", image: "mac-studio-2025"),
//        DeviceInfo(name: "Mac Studio 4", image: "mac-studio-2025"),
//        DeviceInfo(name: "Mac Studio 5", image: "mac-studio-2025"),
//    ]
    
    let colors: [Color] = [.blue, .purple, .teal, .green]
    
    @State private var selectedIndex: Int? = nil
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
                guard let hostname = peer["hostname"] as? String else { return nil }

                return DeviceInfo(
                    name: hostname,
                    image: "mac-studio-2025",
                    tbConnections: peer["tbConnections"] as? String ?? "",
                    ifaceMap: peer["ifaceMap"] as? String ?? ""
                )
            }

            print("UI rebuilt device list:", devices.devices.map { $0.name })

        }
    }

    
    // Whether the user has oppened the app before. Hardcoded for now.
    @State var firstLaunch: Bool = true
    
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
                        GeometryReader { scrollGeo in
                            let scrollMidX = scrollGeo.frame(in: .global).midX

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 60) {
                                    ForEach(Array(devices.devices.enumerated()), id: \.offset) {idx, d in
                                        StageItem(scrollMidX: scrollMidX) {
                                            VStack(spacing: 10) {
                                                DeviceItem(
                                                    name: d.name,
                                                    image: d.image,
                                                    gradientColors: [
//                                                        colors[idx % colors.count],
//                                                        colors[(idx + 1) % colors.count]
                                                    ],
                                                    isExpanded: selectedIndex == idx
                                                )
                                                    .onTapGesture {
                                                        if selectedIndex == idx {
                                                            selectedIndex = nil
                                                        } else {
                                                            selectedIndex = idx
                                                        }
                                                    }
                                                Text(d.name)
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
//                            Spacer()
//                                .frame(height: 20)
//                                .background(.purple)
                            
                            if let graph = graphState.graph {
                                // code for using the new graph view
//                                GeometryReader { geo in
//                                    let drawableGraph = ConvertGraph(size: geo.size, devices: devices.devices, graph: graph)
//
//                                    GraphView(graph: drawableGraph)
//                                        .frame(width: geo.size.width, height: geo.size.height)
//                                    
//                                }
//                                .frame(width: 600, height: 360)
                                
                                // keeping old one for now
                                OldGraphView(nodes:devices.devices)
                                    .frame(width: 600, height: 360)
                            }
                            

                            Spacer()
                                .frame(height: 40)
                                .background(.purple)

                            Text("Ring Topology Detected")
                                .font(.largeTitle)
                                .frame(height: 30)
                                .bold()

                            Spacer()
                                .frame(height: 30)
                        }
                            .frame(width: 700, height: 460)
                    }
                }
                    .frame(height: 460)
                    .animation(.easeInOut(duration: 0.5), value: areNodesFound.b)
                    // check if graph state is correct
                    .onChange(of: areNodesFound.b) { oldValue, newValue in
                        if newValue {
                            print("Nodes found, building graph")
                            buildGraphAndContinue()
                        }
                    }
                    .onReceive(graphState.$graph) { graph in
                        print("View observed Graph change")
                        if let g = graph {
                            print("Nodes:", g.nodes.count)
                            print("Edges:", g.edges.count)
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

                    Button {
                        if !areNodesFound.b {
                            // First press → show graph
                            areNodesFound.b = true
                        } else {
                            // Second press → navigate to launch screen
                            navigateToLaunch = true
                        }
                    } label: {
                        Text(!areNodesFound.b
                             ? "Continue"
                             : "Continue"
                        )
                            .frame(width: 100, height: 25)
                    }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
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
    }
    


    private func buildGraphAndContinue() {
        do {
            let peers = ClusterState.shared.peers

            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
            let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)

            let graph = try FinalGraph.buildGraph(
                nodes: nodes,
                tbHosts: tbHosts
            )

            GraphState.shared.update(graph: graph)
            //showGraph = true

        } catch {
            GraphState.shared.fail(error)
            //showGraph = true
        }
    }
    
    // Convert graph from model to UI using graph model
//    private func ConvertGraph(size: CGSize, graph: GraphModel) -> Graph {
//        let nodeCount = graph.nodes.count
//        
//        let centerX = size.width / 2
//        let centerY = size.height / 2
//        
//        let horizontalSpacing = size.width * 0.3
//        let verticalSpacing = size.height * 0.55
//        
//        func rowXs(items: Int) -> [CGFloat] {
//            let totalWidth = CGFloat(items - 1) * horizontalSpacing
//            let startX = centerX - totalWidth / 2
//            return (0..<items).map {
//                startX + CGFloat($0) * horizontalSpacing
//            }
//        }
//
//        var points: [CGPoint] = []
//
//        switch nodeCount {
//            case 1:
//                points = [
//                    CGPoint(x: centerX, y: centerY)
//                ]
//
//            case 2, 3:
//                let xs = rowXs(items: nodeCount)
//                points = xs.map {
//                    CGPoint(x: $0, y: centerY)
//                }
//
//            case let n where n % 2 == 0:
//                let columns = n / 2
//                let xs = rowXs(items: columns)
//
//                let topY = centerY - verticalSpacing / 2
//                let bottomY = centerY + verticalSpacing / 2
//
//                points =
//                    xs.map { CGPoint(x: $0, y: topY) } +
//                    xs.reversed().map { CGPoint(x: $0, y: bottomY) }
//            default:
//                let topCount = nodeCount / 2
//                let bottomCount = topCount + 1
//
//                let topY = centerY - verticalSpacing / 2
//                let bottomY = centerY + verticalSpacing / 2
//
//                let topXs = rowXs(items: topCount)
//                let bottomXs = rowXs(items: bottomCount)
//
//                points =
//                    topXs.map { CGPoint(x: $0, y: topY) } +
//                    bottomXs.reversed().map { CGPoint(x: $0, y: bottomY) }
//        }
//
//        // come up with a better solution for this
//        // only works with mac studio image
//        let scale = 0.16
//        let nodeSize = CGSize(
//            width: size.width * scale,
//            height: size.width * (scale/2)
//        )
//
//        var nodes: [Node] = []
//        var edges: [Edge] = []
//        
//        
//        for (index, node) in graph.nodes.enumerated() {
//            let pos = points[index]
//                
//            let newNode = Node(
//                index: index,
//                hostUUID: node.hostUUID,
//                ip: node.ip,
//                name: node.name,
//                wifiConnected: node.wifiConnected ?? false,
//                wifiMAC: node.wifiMAC,
//                wifiSSID: node.wifiSSID,
//                frame: CGRect(
//                    origin: CGPoint(x: pos.x - nodeSize.width / 2, y: pos.y - nodeSize.height / 2),
//                    size: nodeSize)
//            )
//            
//            nodes.append(newNode)
//            
//        }
//        
//        for edge in graph.edges {
//            let sourceNode = nodes[edge.from]
//            let destNode = nodes[edge.to]
//            let newEdge = Edge(source: sourceNode.id, destination: destNode.id, type: edge.type, weight: edge.weight)
//            
//            edges.append(newEdge)
//        }
//        
//        
//        
//        let result = Graph(nodes:nodes, edges: edges)
//        
//        return result
//        
//    }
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
        
        
        for (index, device) in devices.enumerated() {
            let pos = points[index]
                
            let newNode = Node(
                index: index,
                hostUUID: device.id,
                ip: "",
                name: device.name,
                wifiConnected: false,
                wifiMAC: "",
                wifiSSID: "",
                frame: CGRect(
                    origin: CGPoint(x: pos.x - nodeSize.width / 2, y: pos.y - nodeSize.height / 2),
                    size: nodeSize)
            )
            
            nodes.append(newNode)
            
        }
        
        // fake edge for now
        if nodeCount >= 2{
            let newEdge = Edge(
                id: nodes[0].id,
                source: nodes[0].id,
                destination: nodes[1].id,
                type: "thunderbolt",
                weight: 1)
            
            edges.append(newEdge)
        }
        
//        for edge in graph.edges {
//            let sourceNode = nodes[edge.from]
//            let destNode = nodes[edge.to]
//            let newEdge = Edge(source: sourceNode.id, destination: destNode.id, type: edge.type, weight: edge.weight)
//            
//            edges.append(newEdge)
//        }
        
        
        
        let result = Graph(nodes:nodes, edges: edges)
        
        return result
        
    }
    
}
    
    
    
