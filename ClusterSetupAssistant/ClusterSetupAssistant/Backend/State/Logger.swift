//
//  Logger.swift
//
//  Created by Madhur Varshney on 2/15/26
//
//  A central logger for the application
//

import os
import Foundation

/// Logger needs to be extended to cover the different sections of the app
extension Logger {
    private static var subsystem = Bundle.main.bundleIdentifier ?? "edu.msu.cse.capstone.ClusterSetupAssistant"

    static let discovery = Logger(subsystem: subsystem, category: "Discovery")
    static let networking = Logger(subsystem: subsystem, category: "Networking")
    static let mlx = Logger(subsystem: subsystem, category: "MLX")
}
