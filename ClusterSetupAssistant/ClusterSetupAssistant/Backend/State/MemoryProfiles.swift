//
//  MemoryProfiles.swift
//  ClusterSetupAssistant
//
//  Created by Madhur Varshney on 3/28/26.
//

import Foundation

enum MemoryProfile: String, CaseIterable, Identifiable {
    case conserve = "Conserve Resources"
    case balanced = "Balanced"
    case highPerformance = "High Performance"
    
    var id: String { self.rawValue }

    /// The totalMemory here should be from ClusterState
    func getEnvironmentVariables(totalMemoryGB: Int) -> [String] {
        switch self {
        case .highPerformance:
            let maxMem = Int(Double(totalMemoryGB) * 0.9)
            return ["export MLX_MAX_MEMORY_GB=\(maxMem)", "export MLX_MAX_CACHE_GB=\(maxMem)"]
        case .balanced:
            let maxMem = Int(Double(totalMemoryGB) * 0.7)
            return ["export MLX_MAX_MEMORY_GB=\(maxMem)", "export MLX_MAX_CACHE_GB=\(maxMem)"]
        case .conserve:
            let maxMem = Int(Double(totalMemoryGB) * 0.4)
            return ["export MLX_MAX_MEMORY_GB=\(maxMem)", "export MLX_MAX_CACHE_GB=\(maxMem)"]
        }
    }
}
