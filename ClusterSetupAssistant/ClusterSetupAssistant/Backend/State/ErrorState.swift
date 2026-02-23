//
//  ClusterLeader.swift
//
//  Created by Madhur Varshney on 2/14/26
//
//  A single state to handle all errors and respective popups across the app 
//

import SwiftUI

@Observable final class ErrorState {
    static let shared = ErrorState()

    var errorMessage: String? = nil
    var showError: Bool = false

    func reportError(_ message: String) {
        DispatchQueue.main.async {
            self.errorMessage = message
            self.showError = true
        }
    }
}