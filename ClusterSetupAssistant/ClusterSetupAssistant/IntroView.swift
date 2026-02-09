//
//  IntroView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This is the intro screen that checks for permissions and stuff.
//  The events (like checking for permissions) are all scripted right now.
//

import SwiftUI

struct IntroView: View {
    // This is what's called a "closure". Basically, it lets the value of onContinue be passed on to ContentView
    // so that can handle which screen is currently being shown. 
    var onContinue: () -> Void

    var body: some View {
        ZStack {
            // Layer 1 of the Zstack is the main content that sits underneath where the popup would go
            VStack(spacing: 0) {
                Text("Set Up Your Mac Cluster")
                    .font(.system(size: 48)) // NOT RESIZABLE so this should be changed later if we decide to make the window resizable
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                    .padding(.bottom, 50)

                //  Nested VStack for better styling of features list
                VStack(alignment: .leading, spacing: 30) {
                    // There's an HStack for each feature described in the Figma
                    HStack(alignment: .top, spacing: 20) {
                        Image(systemName: "cable.connector.horizontal")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 50, height: 40)
                            .foregroundColor(.accentColor)
                            .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Automatically detect all devices in your cluster")
                                .font(.system(size: 20))
                                .fontWeight(.bold)

                            Text("Just connect your devices, the setup assistant will find them and add them to your dashboard")
                                .font(.system(size: 18))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                        }
                    }

                    HStack(alignment: .top, spacing: 20) {
                        Image(systemName: "network")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 50, height: 40)
                            .foregroundColor(.accentColor)
                            .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("See all cluster information in one place")
                                .font(.system(size: 20))
                                .fontWeight(.bold)

                            Text("View connection info, device names, IP addresses, and more in your dashboard overview")
                                .font(.system(size: 18))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                        }
                    }

                    HStack(alignment: .top, spacing: 20) {
                        Image(systemName: "macmini")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 50, height: 40)
                            .foregroundColor(.accentColor)
                            .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Make MLX easy")
                                .font(.system(size: 20))
                                .fontWeight(.bold)

                            Text("Use your Mac devices for machine learning with no hassle and no machine learning knowledge needed")
                                .font(.system(size: 18))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                        }
                    }
                }
                .frame(maxWidth: 600)

                Spacer()


                // This HStack is for the buttons
                HStack(spacing: 20) {
                    Button("Continue") {
                        onContinue()
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                }
                .padding(.bottom, 20)
                
            }
            .padding(50)    // using just padding with directional specifiers just adds padding on all sides
            .frame(width: 800, height: 600) // Locking window size of IntroView for now

        }
        .frame(width: 800, height: 600)
    }
}
