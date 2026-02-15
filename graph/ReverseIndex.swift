//
//  ReverseIndex.swift
//  graph
//
//  Created by Constance Chen on 1/29/26.
//

import Foundation

// mapping from port UUID to (host index, port index)
func buildReverseIndex(tbHosts: [TBHost]) -> ReverseIndex {
    var index = ReverseIndex() // init empty idx

    // build reverse idx
    for (hostIdx, host) in tbHosts.enumerated() {
        for (portIdx, port) in host.ports.enumerated() {
            index[port.portUUID] = (hostIdx, portIdx) // map port UUID to (host index, port index)
        }
    }
    return index
}
