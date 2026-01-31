//
//  DiscoveryViewController.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 1/30/26.
//

import SwiftUI
import Network

struct DiscoveryView: View {
    @StateObject var deviceListener = DeviceListener()
    @StateObject var deviceBrowser = DeviceBrowser()
    
    @State var currentStates: [String] = []
    
    var body: some View {
        HStack{
            Spacer()
        VStack {
            
            ForEach(currentStates, id: \.self) { state in
                Text(state).font(.headline)
            }
            Spacer()
            
            Button("Advertise this device"){
                deviceListener.start()
                currentStates.append("Advertising...")
            }
            Button("Look for devices"){
                deviceBrowser.start()
                currentStates.append("Looking for devices...")
            }
            Button("Stop All"){
                deviceBrowser.stop()
                deviceListener.stop()
                currentStates.removeAll()
            }
            Spacer()
            
            if !deviceBrowser.discoveredDevices.isEmpty{
                HStack{
                    ForEach(deviceBrowser.discoveredDevices, id: \.self) { device in
                        VStack(){
                            Circle().fill(.blue.gradient).frame(width: 50, height: 50)
                            Text(device.debugDescription).font(.caption)
                        }
                    }
                }.padding().glassEffect()
            }
            
        }
        
            Spacer()
        }
    }
}
