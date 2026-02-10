//
//  DashboardView.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 2/9/26.
//

//
//  DashboardView.swift
//  Dashboard
//
//  Created by Paul Lin on 2/4/26.
//

import SwiftUI

enum NodeState {
    case notSetup
    case setupInProgress
    case ready
    case running

    var color: Color {
        switch self {
        case .notSetup: return .red
        case .setupInProgress: return .yellow
        case .ready: return .green
        case .running: return .blue
        }
    }

    var statusText: String {
        switch self {
        case .notSetup: return "Not Setup"
        case .setupInProgress: return "Setup In Progress"
        case .ready: return "Ready"
        case .running: return "Running"
        }
    }

    var jobText: String {
        switch self {
        case .notSetup: return ""
        case .setupInProgress: return ""
        case .ready: return "No Job Running on Cluster"
        case .running: return "mlx_test"
        }
    }
}

struct DashboardView: View {
    @Environment(\.openWindow) private var openWindow
    
    @State var NodeState: NodeState = .notSetup

    var isSetup: Bool {
        NodeState != .notSetup && NodeState != .setupInProgress
    }

    @State private var isHovering = false
    
    var body: some View {
        VStack {
            VStack (spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack (spacing: 6) {
                        Text("Cluster")
                            .font(.body)
                            .bold()

                        Spacer()

                        Text(NodeState.statusText)
                            .font(.callout)
                            .foregroundColor(.gray)

                        Circle()
                            .fill(NodeState.color)
                            .frame(width: 6, height: 6)
                    }

                    Text("Available Memory: 16/26 GB")
                        .font(.callout)
                        .foregroundColor(.gray)
                }
                .padding(.vertical, 10)
                .frame(height: 40)


                if isSetup {
                    Divider()

                    HStack {
                        Text(NodeState.jobText)
                            .font(.callout)
                            .foregroundColor(.gray)
                        Spacer()
                    }
                }
                
                Divider()

                Button(action: {
                    openWindow(id: "cluster-setup")
                }) {
                    HStack {
                        Text(isSetup ? "Cluster Settings..." : "Setup Cluster…")
                        Spacer()
                    }
                        .frame(width: 260, height: 15)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)

                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isHovering ? Color.gray.opacity(0.15) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHovering = hovering
                }
            }
            .frame(width: 260, height: isSetup ? 110 : 85)
        }
        .frame(width: 290, height: isSetup ? 120 : 95)
    }
}
