//
//  ThroughputMonitor.swift
//
//  Created by Madhur Varshney on 3/26/26
//
//  A struct for the points on the live charts
//

import Foundation

struct TelemetryPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let value: Double
}