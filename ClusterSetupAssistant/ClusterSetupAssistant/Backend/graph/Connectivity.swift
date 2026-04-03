//
//  Connectivity.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// NxN connectivity matrix
// rows and cols correspond to TBHosts in the same order as tbHosts array
// entry [i][j] is number of ports on host i connected to host j
func makeConnectivityMatrix(tbHosts: [TBHost], uuidReverseIndex: ReverseIndex) -> [[Int]] {
    let n = tbHosts.count
    var matrix = Array(repeating: Array(repeating: 0, count: n), count: n)

    for (i, host) in tbHosts.enumerated() {
        for port in host.ports {
            guard let peerUUID = port.connectedToUUID,
                  let (j, _) = uuidReverseIndex[peerUUID] else {
                continue
            }

            // verify reverse connection
            let reverseHost = tbHosts[j]

            let isStillConnected = reverseHost.ports.contains {
                $0.connectedToUUID == port.portUUID
            }

            if isStillConnected &&
               isInterfaceActive(port.interface) &&
               isInterfaceActive(reverseHost.ports.first(where: { $0.portUUID == peerUUID })?.interface ?? "") {
                matrix[i][j] += 1
            }
        }
    }

    return matrix
}

// Convert connectivity matrix to list of edges.
// Each edge represents bidirectional connections between two hosts.
func edgesFromMatrix(_ m: [[Int]], type: String = "thunderbolt") -> [GraphEdge] {
    let n = m.count
    var edges: [GraphEdge] = []

    for i in 0..<n {
        for j in (i + 1)..<n {
            let w = m[i][j]
            if w > 0 {
                edges.append(GraphEdge(from: i, to: j, weight: w, type: type))
            }
        }
    }
    return edges
}

func isInterfaceActive(_ name: String) -> Bool {
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0 else { return false }
    defer { freeifaddrs(ifaddrPtr) }

    var ptr = ifaddrPtr
    while ptr != nil {
        let ifa = ptr!.pointee
        if let cName = ifa.ifa_name,
           String(cString: cName) == name {

            let flags = ifa.ifa_flags
            let isUp = (flags & UInt32(IFF_UP)) != 0
            let isRunning = (flags & UInt32(IFF_RUNNING)) != 0

            return isUp && isRunning
        }
        ptr = ifa.ifa_next
    }
    return false
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
