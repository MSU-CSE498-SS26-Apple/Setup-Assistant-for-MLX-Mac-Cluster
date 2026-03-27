//
//  ClusterMonitorView.swift
//  ClusterSetupAssistant
//
//  Created by Madhur Varshney on 3/26/26.
//

import SwiftUI
import Charts

struct TelemetryChart: View {
    let data: [TelemetryPoint]
    let color: Color

    var body: some View {
        Chart(data) { point in
            AreaMark(
                x: .value("Time", point.timestamp),
                y: .value("Value", point.value)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [color.opacity(0.5), color.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            LineMark(
                x: .value("Time", point.timestamp),
                y: .value("Value", point.value)
            )
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...100)
    }
}