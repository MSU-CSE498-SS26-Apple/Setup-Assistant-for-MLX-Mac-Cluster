//
//  ThroughputMonitor.swift
//
//  Created by Madhur Varshney on 3/15/26
//
//  A class to monitor memory data on the Macs
//

import Foundation
import SwiftUI
import Metal

@Observable final class MemoryMonitor {
    static let shared = MemoryMonitor()

    var memoryUsage: Double = 0.0
    var memoryBandwidthPercent: Double = 0.0

    var memoryUsageString: String = "0.0 GB"
    var bandwidthPercentString: String = "0%"

    var bandwidthHistory: [TelemetryPoint] = []

    private var timer: Timer?

    // Using Page ins and outs as a proxy for tracking bandwidth utilization
    private var lastPageIns: UInt = 0
    private var lastPageOuts: UInt = 0
    private var isFirstTick = true

    private let metalDevice = MTLCreateSystemDefaultDevice()

    private let totalMemoryGB: Int = {
        let bytes = ProcessInfo.processInfo.physicalMemory
        return Int((Double(bytes) / 1_073_741_824.0).rounded())
    }()

    func startMonitor() {
        if timer != nil { return }

        isFirstTick = true

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in self?.updateMetrics()
        }
    }

    func stopMonitor() {
        timer?.invalidate()
        timer = nil
    }

    // Consolidating both function calls here to avoid repetition
    private func updateMetrics() {
        updateMLXMemory()
        updateBandwidth()
    }

    // private func updateMLXMemory() {
    //     if let device = metalDevice {
    //         let allocatedBytes = device.currentAllocatedSize
    //         self.memoryUsage = Double(allocatedBytes) / 1_073_741_824.0 // Converting to Gigabytes
    //     }

    //     self.memoryUsageString = String(format: "%.1f GB", self.memoryUsage)
    // }

    // private func updateBandwidth() {
    //     var stats = vm_statistics64()
    //     var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)

    //     let result = withUnsafeMutablePointer(to: &stats) {
    //         $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
    //             host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
    //         }
    //     }

    //     guard result == KERN_SUCCESS else { return }

    //     let currentIns = UInt(stats.pageins)
    //     let currentOuts = UInt(stats.pageouts)

    //     if isFirstTick {
    //         lastPageIns = currentIns
    //         lastPageOuts = currentOuts
    //         isFirstTick = false
    //         return
    //     }

    //     // Calulating the memory bandwidth utilization is done through measuring how many memory pages were moved
    //     let deltaIns = currentIns.subtractingReportingOverflow(lastPageIns).partialValue
    //     let deltaOuts = currentOuts.subtractingReportingOverflow(lastPageOuts).partialValue
    //     let totalPageChurn = deltaIns + deltaOuts

    //     let rawProxy = (Double(totalPageChurn) / 15_000.0) * 100.0
    //     self.memoryBandwidthPercent = min(max(rawProxy, 0.0), 100.0)
        
    //     self.bandwidthPercentString = String(format: "%.0f%%", self.memoryBandwidthProxyPercent)

    //     lastPageIns = currentIns
    //     lastPageOuts = currentOuts
    // }

    private func updateMLXMemory() {
        // Tracking global system memory so something actually shows up on screen
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)

        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }

        guard result == KERN_SUCCESS else { return }

        // Estimating system RAM usage
        let activeBytes = UInt64(stats.active_count) * UInt64(vm_page_size)
        let wiredBytes = UInt64(stats.wire_count) * UInt64(vm_page_size)
        let usedBytes = activeBytes + wiredBytes

        self.memoryUsage = Double(usedBytes) / 1_073_741_824.0 // Converting to Gigabytes
        self.memoryUsageString = String(format: "%.1f / %d GB", self.memoryUsage, self.totalMemoryGB)
    }

    private func updateBandwidth() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)

        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }

        guard result == KERN_SUCCESS else { return }


        // Use page faults as an alternative proxy measure so that something is always showing up on the screen
        let currentFaults = UInt(stats.faults)

        if isFirstTick {
            lastPageIns = currentFaults 
            isFirstTick = false
            return
        }

        let deltaFaults = currentFaults.subtractingReportingOverflow(lastPageIns).partialValue
        
        // 80,000 faults is an estimate of how many page faults maxes out the system
        let rawProxy = (Double(deltaFaults) / 80_000.0) * 100.0 
        self.memoryBandwidthPercent = min(max(rawProxy, 0.0), 100.0)
        
        self.bandwidthPercentString = String(format: "%.0f%%", self.memoryBandwidthPercent)

        let newPoint = TelemetryPoint(timestamp: Date(), value: self.memoryBandwidthPercent)
        self.bandwidthHistory.append(newPoint)
        
        if self.bandwidthHistory.count > 60 { 
            self.bandwidthHistory.removeFirst() 
        }

        lastPageIns = currentFaults
    }
}