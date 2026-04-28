//
//  RuntimeManager.swift
//  ClusterSetupAssistant
//
//  Created by Amelia Marine on 2/13/26.
//

import Foundation

final class RuntimeManager {

    /// Initialized once during app setup
    static var shared: RuntimeManager!

    private let jobRunner: MLXJobRunner
    private let pythonEnvironment: PythonEnvironment

    init(pythonEnvironment: PythonEnvironment) {
        self.pythonEnvironment = pythonEnvironment
        self.jobRunner = MLXJobRunner(pythonEnvironment: pythonEnvironment)
    }

    func launch(_ launch: MLXLaunchMessage, profile: MemoryProfile) throws {
        try jobRunner.start(launch: launch, profile: profile)
    }   

    func stop(jobID: String) {
        jobRunner.stop()
    }

    func currentJobID() -> String? {
        return jobRunner.runningJobID
    }
}
