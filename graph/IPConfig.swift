//
//  IPConfig.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// error type for IP configuration issues
enum IPConfigError: Error, LocalizedError {
    case ranOutOfIPs // no more available local IPs
    
    // provide description for each error case
    var errorDescription: String? {
        // switch on the error case bc there may be multiple cases
        switch self {
        case .ranOutOfIPs:
            return "ran out of available local IPs"
        }
    }
}

// logic from mlx.distributed_config IPConfigurator __init__
// assigns IPs to interfaces based on TBHost port connections
func computeIPAssignments(tbHosts: [TBHost], uuidReverseIndex: ReverseIndex) throws -> [String: [InterfaceIP]] {
    // track assigned ports to avoid double assignment
    var assigned = Set<String>()

    // resulting IP assignments
    // key is "srcNode->dstNode", value is list of InterfaceIP for srcNode to reach dstNode
    var ips: [String: [InterfaceIP]] = [:]

    var ip0 = 0
    var ip1 = 0

    // helper funcs for tokens and keys
    func token(_ h: Int, _ p: Int) -> String { "\(h):\(p)" }
    func key(_ a: Int, _ b: Int) -> String { "\(a)->\(b)" }

    for (srcNode, host) in tbHosts.enumerated() {
        for (srcPort, port) in host.ports.enumerated() {
            guard let peerUUID = port.connectedToUUID else { continue } // skip if no connection
            guard let (dstNode, dstPort) = uuidReverseIndex[peerUUID] else { continue } // skip if peer not found
            
            // skip if already assigned
            if assigned.contains(token(srcNode, srcPort)) { continue }

            // assign IPs
            let ipSrc = "192.168.\(ip0).\(ip1 + 1)"
            let ipDst = "192.168.\(ip0).\(ip1 + 2)"
            let ifaceSrc = port.interface
            let ifaceDst = tbHosts[dstNode].ports[dstPort].interface

            // store assignments bidirectionally
            ips[key(srcNode, dstNode), default: []].append(InterfaceIP(interface: ifaceSrc, ip: ipSrc))
            ips[key(dstNode, srcNode), default: []].append(InterfaceIP(interface: ifaceDst, ip: ipDst))

            // mark as assigned
            assigned.insert(token(srcNode, srcPort))
            assigned.insert(token(dstNode, dstPort))

            // increment IPs
            ip1 += 4
            if ip1 > 255 {
                ip0 += 1
                ip1 = 0
            }
            // check if we ran out of IPs
            if ip0 > 255 {
                throw IPConfigError.ranOutOfIPs
            }
        }
    }

    return ips
}
