//
//  IntroView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is for all the popups.
//

import SwiftUI


// This is the sheet that pops up for device discovery
struct DeviceDiscoveryView: View {
    @Binding var isShown: Bool

    var body: some View {
        VStack(spacing: 20) {
            Text("Device Discovery")
                .font(.title)
                .fontWeight(.bold)

            Text("Devices ready to join the cluster")
                .foregroundColor(.secondary)

            DiscoveryView()
            
            HStack {
                Spacer()
                
                Button("Cancel") {
                    isShown = false
                }

                // This button doesn't really do anything for now, but this is where the handler logic would go
                Button("Confirm") {
                    isShown = false
                }
            }
        }
        .padding()
//        .frame(width: 500, height: 400)
    }
}

// This one's for the "error"
struct ErrorPopup: View {
    @Binding var isShown: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()

            // Important thing to note here to prevent future headaches: 
            // Keep more structural modifiers right after the Stack declaration, and more decorative stuff after
            VStack(spacing: 15) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.largeTitle)
                    .foregroundColor(.red)
                Text("Generic Error Occurred")
                Button("OK") { isShown = false }
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            .cornerRadius(12)
            .frame(width: 250)
        }
    }
}
