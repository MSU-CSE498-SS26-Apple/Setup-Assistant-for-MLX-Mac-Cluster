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

struct DeviceInfo : Identifiable {
    let id = UUID()
    let name: String
    let image: String
}

struct GraphView: View {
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
    
    //    @State private var discoveryService = DiscoveryService()
    //    @State private var hasStartedDiscovery = false
    //    @State private var showGraph = false
    //    @StateObject private var clusterState = ClusterState.shared
    //
    //
    //    @State private var leader: ClusterLeader?
    //    @State private var peer: ClusterPeer?
    //    @State private var statusText: String = "Not connected"
    //
    @State var areNodesFound: Bool = false
    
    var nodes: [DeviceInfo] = [
        DeviceInfo(name: "Mac Studio", image: "mac-studio-2025"),
        DeviceInfo(name: "Mac Studio 1", image: "mac-studio-2025"),
        DeviceInfo(name: "Mac Studio 2", image: "mac-studio-2025"),
        DeviceInfo(name: "Mac Studio 3", image: "mac-studio-2025"),
        DeviceInfo(name: "Mac Studio 4", image: "mac-studio-2025"),
        DeviceInfo(name: "Mac Studio 5", image: "mac-studio-2025"),
    ]
    
    let colors: [Color] = [.blue, .purple, .teal, .green]
    
    @State private var selectedIndex: Int? = nil
    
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
        NavigationStack {
            VStack(spacing: 0) {
                    VStack{
                        if !areNodesFound {
                            Spacer()
                                .frame(height: 45)
    
                            Text("Setting Up a Mac Cluster")
                                .font(.largeTitle)
                                .bold()
                                .frame(height: 30)
                            //                    .background(.blue)
    
                            Spacer()
                                .frame(height: 55)
                            GeometryReader { scrollGeo in
                                let scrollMidX = scrollGeo.frame(in: .global).midX
    
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 60) {
                                        ForEach(nodes.indices, id: \.self) { idx in
                                            StageItem(scrollMidX: scrollMidX) {
                                                VStack(spacing: 10) {
                                                    DeviceItem(
                                                        name: nodes[idx].name,
                                                        image: nodes[idx].image,
                                                        gradientColors: [
                                                            colors[idx % colors.count],
                                                            colors[(idx + 1) % colors.count]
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
                                                    Text(nodes[idx].name)
                                                        .font(.system(size: 11 * 1.2))
                                                }
    
                                            }
                                            .offset(x: calculateOffset(for: idx))
                                            .animation(.spring(response: 0.5, dampingFraction: 0.7), value: selectedIndex)
                                        }
                                    }
                                    .frame(height: 150 + 40)
                                    .padding(.horizontal, (scrollGeo.size.width / 2) - 60)
                                }
                            }
    
                            Spacer()
                                .frame(height: 30)
    
    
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
    
                                GraphView(nodes: nodes)
                                    .frame(width: 600, height: 360)
    
                                Spacer()
                                    .frame(height: 40)
                                    .background(.purple)
    
    
                                Text("Unable To Create Cluster")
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
                        .animation(.easeInOut(duration: 0.5), value: areNodesFound)
    
                    ZStack {
                        if !areNodesFound {
                            Text("Click continue once all your devices are connected")
                                .foregroundColor(.blue)
                                .multilineTextAlignment(.center)
                                .transition(.opacity)
                        } else {
                            Text("Connect all Thunderbolt devices to complete the graph.")
                                .foregroundColor(.blue)
                                .multilineTextAlignment(.center)
                                .transition(.opacity)
                        }
                    }
                        .frame(height: 10)
                        .animation(.easeInOut(duration: 1), value: areNodesFound)
    
                    HStack {
                        NavigationLink {
    //                        WaitingView()
    //                            .navigationBarBackButtonHidden(true)
                        } label: {
                            Text(!areNodesFound
                                 ? "Quit"
                                 : "Set Up Later"
                            )
                                .frame(width: 100, height: 25)
                        }
                        .controlSize(.large)
    
                        Button {
                            if !areNodesFound {
                                areNodesFound = true
                            }
    //                        WaitingView()
    //                            .navigationBarBackButtonHidden(true)
                        } label: {
                            Text(!areNodesFound
                                 ? "Continue"
                                 : "Try Again"
                            )
                                .frame(width: 100, height: 25)
                        }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                        .frame(height: 80)
                }
            }
        }
    }
    
    
    
    //    private func startIfNeeded() {
    //        guard !hasStartedDiscovery else { return }
    //        hasStartedDiscovery = true
    //
    //        discoveryService.start()
    //        connect()
    //    }
    //
    //    private func connect() {
    //        statusText = "Searching for cluster leader..."
    //
    //        // Try immediately
    //        if let leaderDevice = discoveryService.devices.first(where: { $0.isLeader }) {
    //            startPeer(leaderDevice)
    //            return
    //        }
    //
    //        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
    //            if let leaderDevice = discoveryService.devices.first(where: { $0.isLeader }) {
    //                self.startPeer(leaderDevice)
    //            } else {
    //                self.startLeader()
    //            }
    //        }
    //    }
    //
    //    private func startLeader() {
    //        statusText = "No leader found. Becoming leader..."
    //
    //        discoveryService.becomeLeader()
    //
    //        guard let listener = discoveryService.listener else {
    //            print("Listener not ready")
    //            return
    //        }
    //
    //        let newLeader = ClusterLeader(
    //            nodeID: discoveryService.leaderID,
    //            listener: listener
    //        )
    //
    //        leader = newLeader
    //        newLeader.start()
    //
    //        let selfInfo: [String: Any] = [
    //            "role": "leader",
    //            "node_id": discoveryService.leaderID,
    //            "hostname": Host.current().localizedName ?? "This Mac",
    //            "chip_name": SystemInfo.chipName,
    //            "physical_memory": ProcessInfo.processInfo.physicalMemory
    //        ]
    //
    //        ClusterState.shared.update(from: [
    //            "total_peers": 1,
    //            "peers": [selfInfo]
    //        ])
    //
    //        statusText = "Leader ready - waiting for peers"
    //
    //    }
    //
    //    private func startPeer(_ leaderDevice: Device) {
    //
    //        if leaderDevice.id == discoveryService.leaderID {
    //            return
    //        }
    //
    //        statusText = "Joining cluster..."
    //
    //        let params = NWParameters.tcp
    //        params.includePeerToPeer = true
    //
    //        let connection = NWConnection(to: leaderDevice.endpoint, using: params)
    //
    //        connection.stateUpdateHandler = { state in
    //            switch state {
    //            case .ready:
    //                print("Peer TCP ready")
    //
    //                let newPeer = ClusterPeer(
    //                    connection: connection,
    //                    nodeID: self.discoveryService.leaderID
    //                )
    //
    //                self.peer = newPeer
    //                newPeer.start()
    //
    //            case .failed(let error):
    //                print("Peer connection failed:", error)
    //
    //            default:
    //                break
    //            }
    //        }
    //
    //        connection.start(queue: .main)
    //    }
    //
    //    private func buildGraphAndContinue() {
    //        do {
    //            let peers = ClusterState.shared.peers
    //
    //            let nodes = TCPGraphAdapter.makeHostInfos(from: peers)
    //            let tbHosts = TCPGraphAdapter.makeTBHosts(from: nodes, peers: peers)
    //
    //            let graph = try FinalGraph.buildGraph(
    //                nodes: nodes,
    //                tbHosts: tbHosts
    //            )
    //
    //            GraphState.shared.update(graph: graph)
    //            showGraph = true
    //
    //        } catch {
    //            GraphState.shared.fail(error)
    //            showGraph = true
    //        }
    //    }
    //}

