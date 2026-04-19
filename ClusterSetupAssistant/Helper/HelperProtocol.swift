//
//  HelperProtocol.swift
//  ClusterSetupAssistant
//
//  Created by cse498 on 3/29/26.
//

//
//  HelperProtocol.swift
//  ClusterSetupAssistant
//
//  Created by Paul Lin on 3/5/26.
//

import Foundation

/// The protocol that this service will vend as its API. This protocol will also need to be visible to the process hosting the service.
@objc protocol HelperProtocol {

    /// Replace the API of this protocol with an API appropriate to the service you are vending.
    func runCommand(cmd: String, with reply: @escaping (String) -> Void)
}
