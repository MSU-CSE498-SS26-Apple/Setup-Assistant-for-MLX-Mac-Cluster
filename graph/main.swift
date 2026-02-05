//
//  main.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// fake input for local testing
func makeFakeTBHosts() -> [TBHost] {
    // 3 hosts: 0 <-> 1 (two links), 1 <-> 2 (one link)
    // each link is a pair of ports with connectedToUUID pointing to the peer portUUID

    // host 0 ports
    let h0p0 = TBPort(interface: "tb0", portUUID: "H0-P0", connectedToUUID: "H1-P0")
    let h0p1 = TBPort(interface: "tb1", portUUID: "H0-P1", connectedToUUID: "H1-P1")

    // host 1 ports
    let h1p0 = TBPort(interface: "tb0", portUUID: "H1-P0", connectedToUUID: "H0-P0")
    let h1p1 = TBPort(interface: "tb1", portUUID: "H1-P1", connectedToUUID: "H0-P1")

    // host 1 <-> host 2 link (single)
    let h1p2 = TBPort(interface: "tb2", portUUID: "H1-P2", connectedToUUID: "H2-P0")
    let h2p0 = TBPort(interface: "tb0", portUUID: "H2-P0", connectedToUUID: "H1-P2")

    let host0 = TBHost(hostUUID: "HOST-0", ports: [h0p0, h0p1])
    let host1 = TBHost(hostUUID: "HOST-1", ports: [h1p0, h1p1, h1p2])
    let host2 = TBHost(hostUUID: "HOST-2", ports: [h2p0])

    return [host0, host1, host2]
}

// fake host infos
func makeFakeHostInfos() -> [HostInfo] {
    return [
        HostInfo(hostUUID: "HOST-0", name: "mac-0", ip: "10.0.0.10", wifiConnected: true,  wifiSSID: "TestWiFi", wifiMAC: "aa:bb:cc:00:00:00"),
        HostInfo(hostUUID: "HOST-1", name: "mac-1", ip: "10.0.0.11", wifiConnected: true,  wifiSSID: "TestWiFi", wifiMAC: "aa:bb:cc:11:11:11"),
        HostInfo(hostUUID: "HOST-2", name: "mac-2", ip: "10.0.0.12", wifiConnected: false, wifiSSID: nil, wifiMAC: "aa:bb:cc:22:22:22")
    ]
}

// run main logic
let tbHosts = makeFakeTBHosts()
let nodes = makeFakeHostInfos()

do {
    let graph = try FinalGraph.buildGraph(nodes: nodes, tbHosts: tbHosts)

    print("CONNECTIVITY MATRIX")
    for row in graph.matrix { print(row) }

    printConnectivitySummary(nodes: graph.nodes, edges: graph.edges)

    print("\nGraph JSON\n")
    print(try GraphExport.toJSON(graph))

    // Optional: UI-friendly dict
    // print(GraphExport.toDict(graph))
} catch {
    print("Graph build failed: \(error)")
}


// old stuff lol
//let uuidIndex = buildReverseIndex(tbHosts: tbHosts)
//let matrix = makeConnectivityMatrix(tbHosts: tbHosts, uuidReverseIndex: uuidIndex)
//let edges = edgesFromMatrix(matrix)
//
//print("CONNECTIVITY MATRIX")
//for row in matrix {
//    print(row)
//}
//
//do {
//    let ipAssignments = try computeIPAssignments(tbHosts: tbHosts, uuidReverseIndex: uuidIndex)
//
//    let graph = GraphModel(
//        nodes: nodes,
//        matrix: matrix,
//        edges: edges,
//        ipAssignments: ipAssignments
//    )
//
//    printConnectivitySummary(nodes: nodes, edges: edges)
//
//    print("\n Graph JSON")
//    print(exportGraphJSON(graph))
//} catch {
//    print("IP assignment failed: \(error)")
//}

