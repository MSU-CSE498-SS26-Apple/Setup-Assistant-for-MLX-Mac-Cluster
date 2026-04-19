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
    @Environment(\.colorScheme) var colorScheme
    @Binding var show: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            HStack{
                Spacer()
                colorScheme == .light ?
                    IntroIcon(imageName: "app-icon-256") :
                    IntroIcon(imageName: "app-icon-256-dark")
                Spacer()
            }
            
            Text("Welcome to Cluster Setup Assistant")
                .font(.title)
                .bold()
            
            VStack(alignment: .leading, spacing: 20) {
                IntroText(
                    iconName: "macstudio",
                    headlineText: "Automatically discover your devices",
                    bodyText: "Discover nearby supported devices and add them to your cluster."
                )
                IntroText(
                    iconName: "network",
                    headlineText: "Everything in one place",
                    bodyText: "See your devices, connections, and system details together in a single, streamlined dashboard."
                )
                IntroText(
                    iconName: "function",
                    headlineText: "Machine learning, made simple",
                    bodyText: "Put your Macs to work with MLX, no setup headaches or specialized knowledge required."
                )
            }
            
            HStack(alignment: .center){
                Spacer()
                Button {
                    show = false
                } label: {
                    Text("Continue")
                        .frame(width: 100, height: 25)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Spacer()
            }

        }
        .frame(width: 400)
        .padding(50)
    }
}

struct IntroIcon: View {
    let imageName: String
    
    var body: some View {
        Image(imageName)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 50, height: 50)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 3)
    }
}


struct IntroText: View {
    let iconName: String
    let headlineText: String
    let bodyText: String
    
    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: iconName)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundColor(.accentColor)
                .frame(width: 40, height: 32)
                .padding(.trailing, 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(headlineText)
                    .font(.headline)
            
            Text(bodyText)
                .font(.body)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
