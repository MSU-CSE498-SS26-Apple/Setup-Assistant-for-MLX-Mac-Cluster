//
//  DeviceInfo.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 2/9/26.
//

import SwiftUI

struct DeviceItem: View {
    /// Internal model name eg.: Mac16,1
    let modelName: String
    /// Apple silicon chip name
    let chipName: String
    /// Unified Memory in GB
    let unifiedMemory: String
    var isExpanded: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .center) {
                Image(nsImage: NSImage(named: MacIdentifier.identifier[modelName]?[1] ?? "Mac Studio") ?? NSImage(named: "Mac Studio")!)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 100, height: 100)
                    .fixedSize()

                if isExpanded {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(MacIdentifier.identifier[modelName]?[1] ?? "Mac")
                            .font(.title3)
                            .fontWeight(.bold)

                        Text(chipName)
                            .font(.body)
                            .foregroundColor(.secondary)

                        Text(unifiedMemory)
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
//
//            Text(device.name)
//                .offset(y: 25)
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
