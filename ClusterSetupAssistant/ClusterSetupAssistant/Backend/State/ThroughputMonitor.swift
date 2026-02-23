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

    var bytesSent: Int = 0
    var bytesReceived: Int = 0

    var sendRateString: String = "0 MB/s"
    var receiveRateString: String = "0 MB/s"

    private var lastBytesSent: Int = 0
    private var lastBytesReceived: Int = 0

    func startMonitor() {
        if timer != nil {
            return
        }

        // Creating a timer with a 1 second interval
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in guard let self = self else { return }

            // Calculating the differences to measure speed
            let sentDifference = self.bytesSent - self.lastBytesSent
            let receivedDifference = self.bytesReceived - self.lastBytesReceived

            // And then format the value
            self.sendRateString = self.formatBytes(sentDifference)
            self.receiveRateString = self.formatBytes(receivedDifference)

            self.lastBytesSent = self.bytesSent
            self.lastBytesReceived = self.bytesReceived
        }
    }

    func stopMonitor() {
        timer?.invalidate()
        timer = nil
    }

    func addSentBytes(_ count: Int) {
        DispatchQueue.main.async { self.bytesSent += count }
    }

    func addReceivedBytes(_ count: Int) {
        DispatchQueue.main.async { self.bytesReceived += count }
    }

    // Created a function to handle byte formatting based on how much data is being transferred
    private func formatBytes(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()    // A very handy dandy built in class to do this for me :)
        formatter.allowedUnits = [.useMB, .useKB, .useBytes, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes)) + "/s"
    }
}