//
//  NavigationManager.swift
//  ClusterSetupAssistant
//
//  Created by Anika Balakrishnan on 3/19/26.
//

import SwiftUI

@Observable
class NavigationManager {
    var currentView: ViewType = .discovery
    var navigateToLaunch = false
    var navigateToGraph = false
    
    enum ViewType: String {
        case discovery = "DiscoveryView"
        case graph = "PeerGraphView"
        case launch = "PeerLaunchView"
    }
    
    func navigateTo(_ view: ViewType) {
        currentView = view
        
        switch view {
        case .discovery:
            navigateToLaunch = false
            navigateToGraph = false
        case .graph:
            navigateToGraph = true
            navigateToLaunch = false
        case .launch:
            navigateToLaunch = true
            navigateToGraph = false
        }
    }
}
