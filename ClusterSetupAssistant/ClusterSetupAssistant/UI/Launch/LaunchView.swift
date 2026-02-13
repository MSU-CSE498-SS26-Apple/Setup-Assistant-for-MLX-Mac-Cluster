//
//  LaunchView.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/12/26.
//

import SwiftUI

struct LaunchView: View {

    @Environment(AreNodesFound.self) private var areNodesFound
    @Environment(LeaderHolder.self) private var leaderHolder

    var body: some View {
        VStack(spacing: 30) {

            Text("Ready to Launch MLX Job")
                .font(.largeTitle)
                .bold()

            Text("Your cluster is configured and ready.")
                .foregroundColor(.secondary)

            Button {
                guard let leader = leaderHolder.leader else {
                    print("No leader available")
                    return
                }

                let worldSize = leader.getClusterStatus()["total_peers"] as? Int ?? 0
                let jobID = UUID().uuidString

                print("Launching MLX Job")
                print("Job ID:", jobID)
                print("World Size:", worldSize)
                print("Master Port: 29500")

                leader.launchCluster(script: "train.py")

            } label: {
                Text("Launch Job")
                    .frame(width: 200, height: 35)
            }
            .buttonStyle(.borderedProminent)


        }
        .frame(width: 700, height: 500)
    }
}
