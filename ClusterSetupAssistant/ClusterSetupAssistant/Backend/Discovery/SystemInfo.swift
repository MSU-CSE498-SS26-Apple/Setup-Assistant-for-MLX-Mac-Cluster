//
//  SystemInfo.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 2/8/26.
//

import Foundation
import IOKit

enum SystemInfo {
    
    // MARK: - Device Identity
    
    /// User-assigned device name
    static let deviceName: String =
        Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    
    /// host name for networking
    static let hostName: String =
        ProcessInfo.processInfo.hostName
    
    /// Hardware model identifier from system profiler
    static let modelName: String = {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPHardwareDataType", "-json"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        try? process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let hardware = (json["SPHardwareDataType"] as? [[String: Any]])?.first,
            let name = hardware["machine_model"] as? String
        else { return "Unknown Mac" }
        
        return name
    }()
    
    // MARK: - Hardware
    
    /// Chip name
    static let chipName: String = {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }()
    
    /// Unified memory in GB
    static let unifiedMemory: String = {
        let bytes = ProcessInfo.processInfo.physicalMemory
        let gb = Double(bytes) / (1024 * 1024 * 1024)
        return String(format: "%.0f GB", gb)
    }()
    
    // MARK: – Software
    
    static let operatingSystem: String = {
        return ProcessInfo.processInfo.operatingSystemVersionString
    }()
}
