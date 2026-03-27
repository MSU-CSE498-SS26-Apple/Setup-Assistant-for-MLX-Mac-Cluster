//
//  DeviceInfo.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 2/9/26.
//

import SwiftUI

struct DeviceItem: View {
    /// Model name eg.: Mac16,1
    let modelName: String
    /// Apple silicon chip name
    let chipName: String
    /// Unified Memory in GB
    let unifiedMemory: String
    var isExpanded: Bool = false
    
    private let size: CGFloat = 1.2
    
    var body: some View {
        VStack() {
            HStack(spacing: 15 * size) {
                
                Image(nsImage: NSImage(named: MacIdentifier.identifier[modelName]?[1] ?? "Mac Studio") ?? NSImage(named: "Mac Studio")!)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80 * size, height: 80 * size)
                
                    
                    if isExpanded {
                        VStack(alignment: .leading, spacing: 5 * size) {
                            Text(MacIdentifier.identifier[modelName]?[1] ?? "Mac")
                                .font(.system(size: 18 * size, weight: .bold))
                            Text(chipName)
                                .font(.system(size: 10 * size))
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                            Text(unifiedMemory)
                                .font(.system(size: 10 * size))
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                        }
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .padding(.horizontal, 15 * size)
                .frame(width: isExpanded ? 250 * size : 120 * size, height: 120 * size)
                .contentShape(Rectangle())
                .glassEffectWithFallback()
        }
        .frame(width: 120 * size, height: 160 * size)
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
