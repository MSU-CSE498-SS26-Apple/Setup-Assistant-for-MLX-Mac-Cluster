//
//  GraphTest.swift
//  ClusterSetupAssistant
//
//  Created by Constance Chen on 2/4/26.
//
// just pasted over from main

import Foundation

func makeFakeTBHosts() -> [TBHost] {
    let h0p0 = TBPort(interface: "tb0", portUUID: "H0-P0", connectedToUUID: "H1-P0")
    let h0p1 = TBPort(interface: "tb1", portUUID: "H0-P1", connectedToUUID: "H1-P1")

    let h1p0 = TBPort(interface: "tb0", portUUID: "H1-P0", connectedToUUID: "H0-P0")
    let h1p1 = TBPort(interface: "tb1", portUUID: "H1-P1", connectedToUUID: "H0-P1")

    let h1p2 = TBPort(interface: "tb2", portUUID: "H1-P2", connectedToUUID: "H2-P0")
    let h2p0 = TBPort(interface: "tb0", portUUID: "H2-P0", connectedToUUID: "H1-P2")

    let host0 = TBHost(hostUUID: "HOST-0", ports: [h0p0, h0p1])
    let host1 = TBHost(hostUUID: "HOST-1", ports: [h1p0, h1p1, h1p2])
    let host2 = TBHost(hostUUID: "HOST-2", ports: [h2p0])

    return [host0, host1, host2]
}

func makeFakeHostInfos() -> [HostInfo] {
    return [
        HostInfo(hostUUID: "HOST-0", name: "mac-0", ip: "10.0.0.10", wifiConnected: true,  wifiSSID: "TestWiFi", wifiMAC: "aa:bb:cc:00:00:00"),
        HostInfo(hostUUID: "HOST-1", name: "mac-1", ip: "10.0.0.11", wifiConnected: true,  wifiSSID: "TestWiFi", wifiMAC: "aa:bb:cc:11:11:11"),
        HostInfo(hostUUID: "HOST-2", name: "mac-2", ip: "10.0.0.12", wifiConnected: false, wifiSSID: nil,        wifiMAC: "aa:bb:cc:22:22:22")
    ]
}
