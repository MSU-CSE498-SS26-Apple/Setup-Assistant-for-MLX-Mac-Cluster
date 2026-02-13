//
//  LaunchView.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/12/26.
//

import SwiftUI
import UniformTypeIdentifiers

struct LaunchView: View {

    @Environment(AreNodesFound.self) private var areNodesFound
    @Environment(LeaderHolder.self) private var leaderHolder

    @State private var selectedScriptURL: URL?
    @State private var showFileImporter = false

    var body: some View {
        VStack(spacing: 30) {

            Text("Ready to Launch MLX Job")
                .font(.largeTitle)
                .bold()

            Text("Upload a Python training script to run on the cluster.")
                .foregroundColor(.secondary)

            //  Upload Button
            Button("Upload Training Script") {
                showFileImporter = true
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.pythonScript],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        if url.startAccessingSecurityScopedResource() {
                            selectedScriptURL = url
                            print("Selected file:", url.lastPathComponent)
                        } else {
                            print("Failed to access security scoped resource")
                        }
                    }
                case .failure(let error):
                    print("File selection failed:", error)
                }
            }


            if let url = selectedScriptURL {
                Text("Selected: \(url.lastPathComponent)")
                    .foregroundColor(.green)
            }

            // Launch Button
            Button {
                guard let leader = leaderHolder.leader else {
                    print("No leader available")
                    return
                }

                guard let scriptURL = selectedScriptURL else {
                    print("No script selected")
                    return
                }

                leader.launchCluster(scriptURL: scriptURL)

            } label: {
                Text("Launch Job")
                    .frame(width: 200, height: 35)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedScriptURL == nil)

        }
        .frame(width: 700, height: 500)
    }
}

