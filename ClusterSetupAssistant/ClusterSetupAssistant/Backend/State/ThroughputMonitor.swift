//
//  ThroughputMonitor.swift
//
//  Created by Madhur Varshney on 2/15/26
//
//  A class to help monitor data throughput between the Macs
//

import Foundation
import SwiftUI

@Observable final class ThroughputMonitor {
    static let shared = ThroughputMonitor()

    private var timer: Timer?

    var sendRateString: String = "0 KB/s"
    var receiveRateString: String = "0 KB/s"

    private var lastBytesSent: UInt64 = 0
    private var lastBytesReceived: UInt64 = 0
    private var isFirstTick: Bool = true

    func startMonitor() {
        if timer != nil {
            return
        }

        isFirstTick = true

        // Creating a timer with a 1 second interval
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in guard let self = self else { return }

            let (currentBytesReceived, currentBytesSent) = self.getSystemNetworkStats()

            // Basic setup work on the first tick
            if self.isFirstTick {
                self.lastBytesSent = currentBytesSent
                self.lastBytesReceived = currentBytesReceived
                self.isFirstTick = false
                return
            }

            // Calculating the differences to measure speed
            // sorry madhur i was getting an error here i'll change it back if it causes more issues
            let sentDifference = currentBytesSent >= self.lastBytesSent ? currentBytesSent - self.lastBytesSent : 0
            let receivedDifference = currentBytesReceived >= self.lastBytesReceived ? currentBytesReceived - self.lastBytesReceived : 0
//            let sentDifference = currentBytesSent - self.lastBytesSent
//            let receivedDifference = currentBytesReceived - self.lastBytesReceived

            // And then format the value
            self.sendRateString = self.formatBytes(sentDifference)
            self.receiveRateString = self.formatBytes(receivedDifference)

            self.lastBytesSent = currentBytesSent
            self.lastBytesReceived = currentBytesReceived
        }
    }

    func stopMonitor() {
        timer?.invalidate()
        timer = nil
    }

    private func getSystemNetworkStats() -> (received: UInt64, sent: UInt64) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?

        // Using getifaddrs for interface addresses
        guard getifaddrs(&ifaddr) == 0 else { return (0, 0) }

        defer { freeifaddrs(ifaddr) }

        var ptr = ifaddr
        var totalBytesIn: UInt64 = 0
        var totalBytesOut: UInt64 = 0

        while let interface = ptr?.pointee {
            // Moves the pointer forward at the start to avoid an infinite loop
            ptr = interface.ifa_next

            guard let ifaName = interface.ifa_name,
                let ifaAddr = interface.ifa_addr else {
                    continue
                }
            
            let name = String(cString: ifaName)

            // This is to try to ignore internal processes
            if name != "lo0" {
                let addrFamily = ifaAddr.pointee.sa_family

                if addrFamily == UInt8(AF_LINK) {
                    if let data = interface.ifa_data {
                        let networkData = data.assumingMemoryBound(to: if_data.self).pointee

                        totalBytesIn += UInt64(networkData.ifi_ibytes)
                        totalBytesOut += UInt64(networkData.ifi_obytes)
                    }
                }
            }
        }

        return (totalBytesIn, totalBytesOut)
    }

    // Created a function to handle byte formatting based on how much data is being transferred
    private func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()    // A very handy dandy built in class to do this for me :)
        formatter.allowedUnits = [.useMB, .useKB, .useBytes, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes)) + "/s"
    }
}
