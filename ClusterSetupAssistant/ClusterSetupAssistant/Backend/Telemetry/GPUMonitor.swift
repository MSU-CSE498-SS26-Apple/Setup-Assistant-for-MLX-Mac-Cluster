//
//  ThroughputMonitor.swift
//
//  Created by Madhur Varshney on 3/15/26
//
//  A class to monitor GPU Usage on the Macs
//

import Foundation
import SwiftUI
import IOKit

@Observable final class GPUMonitor {
    static let shared = GPUMonitor()

    var gpuUtilization: Double = 0.0
    var gpuString: String = "0.0%"

    var gpuHistory: [TelemetryPoint] = []

    private var timer: Timer?

    func startMonitor() {
        if timer != nil { return }

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in self?.updateMetrics()
        }
    }

    func stopMonitor() {
        timer?.invalidate()
        timer = nil
    }

    private func updateMetrics() {
        // AGXAccelerator only works on Apple Silicon, so it won't work on the lab iMacs
        let matchingDict = IOServiceMatching("AGXAccelerator")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matchingDict)
        
        if service != 0 {
            if let performanceStatsCF = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0),
            let performanceStats = performanceStatsCF.takeRetainedValue() as? [String: Any] {
                
                // Int didn't work, so I changed it to NSNumber (which seems to be working)
                if let utilization = performanceStats["Device Utilization %"] as? NSNumber {
                    self.gpuUtilization = utilization.doubleValue
                    self.gpuString = "\(utilization.intValue)%"

                    // Adding data point to history tracker
                    let newPoint = TelemetryPoint(timestamp: Date(), value: self.gpuUtilization)
                    self.gpuHistory.append(newPoint)

                    if self.gpuHistory.count > 60 {
                        self.gpuHistory.removeFirst()
                    }
                }
            }
            IOObjectRelease(service)
        }
    }
}
