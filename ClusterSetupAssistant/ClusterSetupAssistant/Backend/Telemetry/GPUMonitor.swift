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
        // AGX Accelerator use specific to Apple Silicon GPUs, so this probably won't work with lab iMacs
        let matchingDict = IOServiceNameMatching("AGXAccelerator")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matchingDict)
        
        if service != 0 {
            // Core Foundation type needs to be processed
            if let performanceStatsCF = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0),
                let performanceStats = performanceStatsCF.takeRetainedValue() as? [String: Any] {
                    if let utilization = performanceStats["Device Utilization %"] as? Int {
                        self.gpuUtilization = Double(utilization)
                        self.gpuString = "\(utilization)%"
                    }
                }
                IOObjectRelease(service)
        }
    }
}
