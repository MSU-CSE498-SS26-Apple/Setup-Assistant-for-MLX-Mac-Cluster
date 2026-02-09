//
//  SystemInfo.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 2/8/26.
//

import Foundation

enum SystemInfo {
    static let chipName: String = {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)

        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)

        return String(cString: buffer)
    }()
}
