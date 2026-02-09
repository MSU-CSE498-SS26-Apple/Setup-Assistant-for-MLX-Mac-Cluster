//
//  IntroView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is for all the popups.
//

import SwiftUI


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
