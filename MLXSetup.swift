//
// MLXSetup.swift
// wrapper for automating distributed test runs
//

import Foundation

// get value for a flag
// String? returns nil if flag DNE
func getValue(flag: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else {
        return nil
    }
    return args[i + 1]
}

// check if a flag exists
func hasFlag(flag: String) -> Bool {
    CommandLine.arguments.contains(flag)
}

// run a command in the shell or just print
// documentation that i got this from
// https://developer.apple.com/documentation/Foundation/Process
func run(command: [String], dryRun: Bool) -> Int32 {
    print("$ " + command.joined(separator: " "))
    if dryRun { return 0 }

    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env") // use env to find commands
    p.arguments = command // pass command as args
    p.standardOutput = FileHandle.standardOutput // standard output of receiver
    p.standardError = FileHandle.standardError // standard error of receiver

    do {
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
    catch {
        print("Failed to run command:", error)
        return 1
    }
}

// flags
let dryRun = hasFlag(flag: "--dry-run")
let verbose = hasFlag(flag: "--verbose")

// optional args
let hosts = getValue(flag: "--hosts")
let testScript = getValue(flag: "--test-script") ?? "test.py"
let hostfile = getValue(flag: "--output-hostfile") ?? "hosts.json"

// for local testing
let localN = getValue(flag: "--local-n").flatMap { Int($0) }

// check that test script exists
if !FileManager.default.fileExists(atPath: testScript) {
    print("No test script found:", testScript)
    exit(1)
}

// testing locally
if let n = localN {
    let command = ["mlx.launch", "-n", String(n), "--backend", "ring", testScript]
    exit(run(command: command, dryRun: dryRun))
}

// multi-host mode needs hosts
guard let hosts = hosts else {
    print("--hosts is required unless --local-n is used")
    exit(1)
}

// build mlx.distributed_config command
var configCommand = ["mlx.distributed_config"]
if verbose { configCommand.append("--verbose") }

configCommand += [
    "--hosts", hosts,
    "--backend", "ring",
    "--over", "thunderbolt",
    "--output-hostfile", hostfile
]

// launch command
let launchCommand = ["mlx.launch", "--hostfile", hostfile, testScript]

// run setup then launch
let s1 = run(command: configCommand, dryRun: dryRun) // runs setup
if s1 != 0 { exit(s1) } // 0 means success

let s2 = run(command: launchCommand, dryRun: dryRun) // runs launch
exit(s2)

