//
//  DeviceInfo.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 2/9/26.
//

import SwiftUI

struct DeviceItem: View {
    let device: DeviceInfo
    var isExpanded: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .center) {
                Image(nsImage: NSImage(named: MacIdentifier.identifier[device.modelName]?[1] ?? "Mac Studio") ?? NSImage(named: "Mac Studio")!)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 100, height: 100)
                    .fixedSize()
                if isExpanded {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(MacIdentifier.identifier[device.modelName]?[1] ?? "Mac")
                            .font(.title3)
                            .fontWeight(.bold)
                        Text(device.chipName)
                            .font(.body)
                            .foregroundColor(.secondary)
                        Text(device.unifiedMemory)
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    .transition(
                        .opacity.combined(with: .move(edge: .trailing))
                    )
                    .frame(width: 100)
                }
            }
            .padding(.vertical, 25)
            .padding(.horizontal, isExpanded ? 40 : 25)
            .glassEffectWithFallback()
            .animation(.easeInOut(duration: 0.25), value: isExpanded)
        }
        .fixedSize()
    }
}


extension View {
    @ViewBuilder
    func glassEffectWithFallback(radius: CGFloat = .infinity) -> some View {
        if #available(macOS 26.0, *) {
            self
                .glassEffect(in: RoundedRectangle(cornerRadius: radius))
        } else {
            self
                .background(
                    RoundedRectangle(cornerRadius: radius)
                        .fill(.ultraThinMaterial)
                )
        }
    }
}
