//
//  DeviceInfo.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 2/9/26.
//

import SwiftUI

struct DeviceItem: View {
    let name: String
    let image: String
    let gradientColors: [Color]
    var isExpanded: Bool = false
    
    private let size: CGFloat = 1.2
    
    var body: some View {
        VStack() {
            HStack(spacing: 15 * size) {
                    Image(image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 80 * size, height: 80 * size)
                    
                    if isExpanded {
                        VStack(alignment: .leading, spacing: 5 * size) {
                            Text("Mac Studio")
                                .font(.system(size: 18 * size, weight: .bold))
                            Text("Apple M4")
                                .font(.system(size: 10 * size))
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                            Text("128 GB")
                                .font(.system(size: 10 * size))
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                        }
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .padding(.horizontal, 15 * size)
                .frame(width: isExpanded ? 250 * size : 120 * size, height: 120 * size)
                .background(
                            Group {
                                if #available(macOS 26.0, *) {
                                    RoundedRectangle(cornerRadius: .infinity)
                                        .glassEffect()
                                } else {
                                    RoundedRectangle(cornerRadius: .infinity)
                                        .fill(.ultraThinMaterial)
                                }
                            }
                        )
        }
        .frame(width: 120 * size, height: 160 * size)
    }
}

