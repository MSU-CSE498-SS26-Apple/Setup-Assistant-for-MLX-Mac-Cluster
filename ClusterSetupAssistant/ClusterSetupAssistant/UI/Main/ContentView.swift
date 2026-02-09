//
//  ContentView.swift
//  Cluster Tool Demo
//
//  Created by Madhur Varshney on 1/25/26.
//
//  This would be the main content area, the actual content itself is determined by the State variable. 
//  The rest of the screens make more sense to be implemented in separate files. 
//

import SwiftUI

struct ContentView: View {
    // This variable basically decides which view is currently being shown
    @State private var isMainActive = false

    var body: some View {
        if isMainActive {
            MainView()
        } 
        else {
            // You have to click continue on the intro screen to be able to switch to the main node screen
            IntroView(onContinue: {
                isMainActive = true
            })
        }
    }
}
