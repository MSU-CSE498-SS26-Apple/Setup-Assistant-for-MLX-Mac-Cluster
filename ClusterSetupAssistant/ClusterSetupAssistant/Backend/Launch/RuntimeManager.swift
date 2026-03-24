//
//  RuntimeManager.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/13/26.
//

import Foundation

final class RuntimeManager {

    static var shared: RuntimeManager!

    private let jobRunner: MLXJobRunner
    private let pythonEnvironment: PythonEnvironment

    init(pythonEnvironment: PythonEnvironment) {
        self.pythonEnvironment = pythonEnvironment
        self.jobRunner = MLXJobRunner(pythonEnvironment: pythonEnvironment)
    }

    func launch(_ launch: MLXLaunchMessage) throws {
        try jobRunner.start(launch: launch)
    }   

    func stop(jobID: String) {
        jobRunner.stop()
    }

    func currentJobID() -> String? {
        return jobRunner.runningJobID
    }

    private func runtimeError(_ message: String) -> NSError {
        NSError(domain: "RuntimeManager", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
