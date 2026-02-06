//
//  DaemonMain.swift
//
//  Created by Amelia Marine on 1/30/26.
//

import Foundation
import Network

@main
struct DaemonMain {
    static func main() {
        if CommandLine.arguments.contains("--leader") {
            do {
                let leader = try ClusterLeader()
                leader.start()
            } catch {
                print("Failed to start leader:", error)
            }
        }

        RunLoop.main.run()
    }
}
