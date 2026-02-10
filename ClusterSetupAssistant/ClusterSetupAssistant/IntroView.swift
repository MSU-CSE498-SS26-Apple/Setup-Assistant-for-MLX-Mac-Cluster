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
    var body: some View {
        NavigationStack {
            VStack {
                VStack(spacing: 0) {
                    Text("Set Up Your Mac Cluster")
                        .font(.system(size: 48))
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
                    
                    Spacer()
                    
                    HStack {
                        NavigationLink {

                        } label: {
                            Text("Quit")
                                .frame(width: 100, height: 25)
                        }
                        .controlSize(.large)
    
                        NavigationLink {
                            DiscoveryView()
                                .navigationBarBackButtonHidden(true)
                        } label: {
                            Text("Continue")
                                .frame(width: 100, height: 25)
                        }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                        .frame(height: 80)
                }
                
            }
        }
    }
}
