//
//  TBObserver.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 2/7/26.
//  This uses the domain_uuid_key under the bus (for host) and domain_uuid_key under _items (for remote) to match the ports

import Observation


import Foundation

struct ThunderboltReport: Decodable {
    let SPThunderboltDataType: [ThunderboltBus]
}

struct ThunderboltBus: Decodable {
    let name: String?
    let switchUID: String?
    let domainUUID: String?
    let receptacle: Receptacle?
    let devices: [ThunderboltDevice]?

    enum CodingKeys: String, CodingKey {
        case name = "_name"
        case switchUID = "switch_uid_key"
        case domainUUID = "domain_uuid_key"
        case receptacle = "receptacle_1_tag"
        case devices = "_items"
    }
}

struct Receptacle: Decodable {
    let status: String?
    enum CodingKeys: String, CodingKey {
        case status = "receptacle_status_key"
    }
}

struct ThunderboltDevice: Decodable {
    let name: String?
    let domainUUID: String? // This matches the Bus UUID of the OTHER Mac
    
    enum CodingKeys: String, CodingKey {
        case name = "_name"
        case domainUUID = "domain_uuid_key"
    }
}

// Result container to make the data easy to use
struct ThunderboltLink {
    let localPortName: String
    let localDomainID: String
    let remoteDeviceName: String
    let remoteDomainID: String
}

@Observable class TBObserver {
    
    func detect() {
        do {
            let activeLinks = try getConnectedThunderboltIDs()
            
            for link in activeLinks {
                print("--- Active Thunderbolt Link ---")
                print("Local Port   : \(link.localPortName)")
                print("Local ID     : \(link.localDomainID)")
                print("Connected To : \(link.remoteDeviceName)")
                print("Remote ID    : \(link.remoteDomainID)")
                print("-------------------------------")
            }
        } catch {
            print("Error mapping ports: \(error)")
        }
    }
    
    
    func fetchThunderboltJSON(timeout: TimeInterval = 10) throws -> Data {

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPThunderboltDataType", "-json"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        try process.run()

        // Timeout protection
        let deadline = Date().addingTimeInterval(timeout)

        while process.isRunning {
            if Date() > deadline {
                process.terminate()
                throw NSError(domain: "system_profiler_timeout", code: 1)
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        return pipe.fileHandleForReading.readDataToEndOfFile()
    }
    
    func getConnectedThunderboltIDs() throws -> [ThunderboltLink] {
        let data = try fetchThunderboltJSON()
        let report = try JSONDecoder().decode(ThunderboltReport.self, from: data)
        
        var links: [ThunderboltLink] = []
        
        for bus in report.SPThunderboltDataType {
            // Only look at ports that have an active connection
            if bus.receptacle?.status == "receptacle_connected",
               let localID = bus.domainUUID,
               let connectedDevices = bus.devices {
                
                for device in connectedDevices {
                    let link = ThunderboltLink(
                        localPortName: bus.name ?? "Unknown Port",
                        localDomainID: localID,
                        remoteDeviceName: device.name ?? "Unknown Device",
                        remoteDomainID: device.domainUUID ?? "N/A"
                    )
                    links.append(link)
                }
            }
        }
        return links
    }
}





