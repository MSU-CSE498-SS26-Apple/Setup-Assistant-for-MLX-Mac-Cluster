//
//  ThroughputMonitor.swift
//
//  Created by Madhur Varshney on 3/13/26
//
//  A class to monitor thermal data on the Macs
//

import Foundation
import SwiftUI

@Observable final class ThermalMonitor {
    static let shared = ThermalMonitor()
    
    // Initial value of "nominal", but probably should be changed for testing purposes
    var thermalState: ProcessInfo.ThermalState = .nominal
    var thermalStateString: String = "Nominal"

    private var isActive = false

    func startMonitor() {
        guard !isActive else { return }
        isActive = true

        updateState()

        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateState()
        }
    }

    private func updateState() {
        let state = ProcessInfo.processInfo.thermalState
        self.thermalState = state

        switch state {
            case .nominal:
                self.thermalStateString = "Nominal"
        case .fair:
                self.thermalStateString = "Fair"
            case .serious:
                self.thermalStateString = "Serious"
            case .critical:
                self.thermalStateString = "Critical"
            @unknown default:
                self.thermalStateString = "Unknown"
        }
    }
}
