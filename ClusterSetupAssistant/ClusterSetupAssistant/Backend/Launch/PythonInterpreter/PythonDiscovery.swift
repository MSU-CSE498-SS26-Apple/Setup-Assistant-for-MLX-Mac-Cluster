//
//  PythonDiscovery.swift
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 3/12/26.
//

import Foundation

// MARK: - Models

/// A Python interpreter installation discovered on the local machine.
///
/// Produced by ``PythonInterpreterDiscovery`` and managed by ``PythonEnvironment``.
public struct PythonInterpreter: Hashable, Identifiable, Comparable {
    public var id: String { resolvedExecutablePath }

    public let resolvedExecutablePath: String
    public let discoveredPath: String
    public let installRoot: String
    public let version: String
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let source: InterpreterSource

    public private(set) var mlxAvailable: Bool = false
    public private(set) var mlxVersion: String?
    /// `false` until an MLX availability check has been run for this interpreter.
    public private(set) var mlxCheckCompleted: Bool = false

    public var displayName: String {
        "Python \(version) - \(installRoot)"
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    /// Returns a copy of this interpreter with MLX availability fields populated.
    public func withMLXInfo(available: Bool, version: String?) -> PythonInterpreter {
        var copy = self
        copy.mlxAvailable = available
        copy.mlxVersion = version
        copy.mlxCheckCompleted = true
        return copy
    }

    /// Short status string for use in the interpreter picker (e.g. `"MLX 0.22.0"` or `"MLX not installed"`).
    public var mlxStatusText: String {
        guard mlxCheckCompleted else { return "Checking MLX..." }
        if mlxAvailable {
            if let version = mlxVersion {
                return "MLX \(version)"
            }
            return "MLX available"
        } else {
            return "MLX not installed"
        }
    }
}

/// Where a Python interpreter was installed from.
public enum InterpreterSource: Hashable {
    case system
    case homebrew
    case framework
    case conda(environmentName: String)
    case virtualenv
    case pyenv
    case unknown
}

// MARK: - Discovery

/// Discovers Python interpreters by scanning PATH, known install roots, framework versions,
/// and conda environments. Work is synchronous.
///
/// For async use, see ``PythonEnvironment``.
public final class PythonInterpreterDiscovery {
    private static let minimumMajor = 3
    private static let minimumMinor = 10
    private static let versionCheckTimeout: TimeInterval = 5

    public init() {}

    /// Returns all valid Python 3.10+ interpreters found on this machine, deduplicated and sorted newest-first.
    public func discover() -> [PythonInterpreter] {
        let condaEnvs = scanCondaEnvironments()

        var candidates = Set<String>()
        candidates.formUnion(scanExecutables(in: binDirectories()))
        candidates.formUnion(scanFrameworkVersions())
        candidates.formUnion(scanPyenvVersions())
        candidates.formUnion(condaEnvs.keys)

        var results: [PythonInterpreter] = []
        for path in candidates {
            switch validate(path: path, condaEnvironmentName: condaEnvs[path]) {
            case .success(let interpreter):
                results.append(interpreter)
            case .failure(let reason):
                print("[PythonDiscovery] Skipped \(path): \(reason)")
            }
        }

        var seen = Set<String>()
        return results
            .filter { seen.insert($0.resolvedExecutablePath).inserted }.sorted().reversed()
    }
}

// MARK: - Validation

private extension PythonInterpreterDiscovery {

    enum ValidationError: Error, CustomStringConvertible {
        case notExecutable(String)
        case launchFailed(String, Error)
        case timeout(String)
        case versionUnreadable(String, String)
        case tooOld(String, String)

        var description: String {
            switch self {
            case .notExecutable(let p): return "not executable: \(p)"
            case .launchFailed(let p, let e): return "launch failed at \(p): \(e.localizedDescription)"
            case .timeout(let p): return "timed out at \(p)"
            case .versionUnreadable(let p, let raw): return "unreadable version '\(raw)' at \(p)"
            case .tooOld(let p, let v): return "version \(v) too old at \(p)"
            }
        }
    }

    struct VersionInfo {
        let versionString: String
        let major: Int
        let minor: Int
        let patch: Int
    }

    func validate(path: String, condaEnvironmentName: String?) -> Result<PythonInterpreter, ValidationError> {
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path

        guard FileManager.default.isExecutableFile(atPath: resolved) else {
            return .failure(.notExecutable(resolved))
        }

        let rawVersion: String
        switch runVersionCheck(at: resolved) {
            case .success(let v): rawVersion = v
            case .failure(let e): return .failure(e)
        }

        guard let info = parseVersion(rawVersion) else {
            return .failure(.versionUnreadable(resolved, rawVersion))
        }

        let meetsMinimum = info.major > Self.minimumMajor ||
            (info.major == Self.minimumMajor && info.minor >= Self.minimumMinor)
        guard meetsMinimum else {
            return .failure(.tooOld(resolved, info.versionString))
        }

        let installRoot = URL(fileURLWithPath: resolved)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .path

        return .success(PythonInterpreter(
            resolvedExecutablePath: resolved,
            discoveredPath: path,
            installRoot: installRoot,
            version: info.versionString,
            major: info.major,
            minor: info.minor,
            patch: info.patch,
            source: classifySource(resolved: resolved, installRoot: installRoot, condaEnvName: condaEnvironmentName)
        ))
    }

    func runVersionCheck(at path: String) -> Result<String, ValidationError> {
        let process = Process()
        let stdout = Pipe()
        let stderr = Pipe()

        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["--version"]
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return .failure(.launchFailed(path, error))
        }

        DispatchQueue.global().asyncAfter(deadline: .now() + Self.versionCheckTimeout) {
            if process.isRunning { process.terminate() }
        }
        process.waitUntilExit()

        for pipe in [stdout, stderr] {
            let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if text.hasPrefix("Python") {
                return .success(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        return .failure(.versionUnreadable(path, ""))
    }

    func parseVersion(_ raw: String) -> VersionInfo? {
        let stripped = raw
            .replacingOccurrences(of: "Python ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Drop pre-release suffixes like "3.12.0rc1" before splitting on "."
        let numericPrefix = stripped.prefix(while: { $0.isNumber || $0 == "." })
        let parts = numericPrefix.split(separator: ".").prefix(3).compactMap { Int($0) }

        guard parts.count >= 2 else { return nil }

        return VersionInfo(
            versionString: stripped,
            major: parts[0],
            minor: parts[1],
            patch: parts.count > 2 ? parts[2] : 0
        )
    }

    func classifySource(resolved: String, installRoot: String, condaEnvName: String?) -> InterpreterSource {
        if let name = condaEnvName { return .conda(environmentName: name) }

        let pyvenvCfg = URL(fileURLWithPath: installRoot).appendingPathComponent("pyvenv.cfg").path
        if FileManager.default.fileExists(atPath: pyvenvCfg) { return .virtualenv }

        if resolved.contains("/opt/homebrew") || resolved.contains("/usr/local/opt") { return .homebrew }
        if resolved.contains("Python.framework") { return .framework }
        if resolved.contains("/.pyenv/versions/") { return .pyenv }
        if resolved.hasPrefix("/usr") { return .system }

        return .unknown
    }
}

// MARK: - Scanning

private extension PythonInterpreterDiscovery {

    func binDirectories() -> [String] {
        var seen = Set<String>()
        var dirs: [String] = []

        let candidates = pathDirectories() + [
            "/usr/bin",
            "/usr/local/bin",
            "/opt/homebrew/bin",
            "/opt/homebrew/opt/python/bin",
            "/usr/local/opt/python/bin"
        ]

        for dir in candidates where seen.insert(dir).inserted {
            dirs.append(dir)
        }
        return dirs
    }

    func pathDirectories() -> [String] {
        (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
    }

    func scanExecutables(in directories: [String]) -> Set<String> {
        let names = ["python3", "python3.10", "python3.11", "python3.12", "python3.13", "python3.14", "python"]
        var found = Set<String>()

        for dir in directories {
            for name in names {
                let fullPath = URL(fileURLWithPath: dir).appendingPathComponent(name).path
                if FileManager.default.isExecutableFile(atPath: fullPath) {
                    found.insert(fullPath)
                }
            }
        }
        return found
    }

    func scanFrameworkVersions() -> Set<String> {
        let base = "/Library/Frameworks/Python.framework/Versions"
        guard let versions = try? FileManager.default.contentsOfDirectory(atPath: base) else { return [] }

        var found = Set<String>()
        for version in versions where version != "Current" {
            let path = "\(base)/\(version)/bin/python3"
            if FileManager.default.isExecutableFile(atPath: path) {
                found.insert(path)
            }
        }
        return found
    }

    func scanCondaEnvironments() -> [String: String] {
        let process = Process()
        let stdout = Pipe()

        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["conda", "env", "list", "--json"]
        process.standardOutput = stdout
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [:] }
        } catch {
            return [:]
        }

        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let envPaths = json["envs"] as? [String]
        else { return [:] }

        var result: [String: String] = [:]
        for envPath in envPaths {
            let bin = URL(fileURLWithPath: envPath).appendingPathComponent("bin/python3").path
            guard FileManager.default.isExecutableFile(atPath: bin) else { continue }
            result[bin] = URL(fileURLWithPath: envPath).lastPathComponent
        }
        return result
    }

    func scanPyenvVersions() -> Set<String> {
        let base = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent(".pyenv/versions")
            .path

        guard let versions = try? FileManager.default.contentsOfDirectory(atPath: base) else { return [] }

        var found = Set<String>()
        for version in versions {
            let path = "\(base)/\(version)/bin/python3"
            if FileManager.default.isExecutableFile(atPath: path) {
                found.insert(path)
            }
        }
        return found
    }
}

// MARK: - MLX Detection

extension PythonInterpreterDiscovery {

    /// Returns whether MLX is available in the given interpreter, along with its version string.
    public func checkMLX(for interpreter: PythonInterpreter) -> (available: Bool, version: String?) {
        return checkMLX(at: interpreter.resolvedExecutablePath)
    }

    /// Runs `import mlx.core` in the interpreter at `path` and returns its availability and version.
    public func checkMLX(at path: String) -> (available: Bool, version: String?) {
        print("[MLX Check] Checking MLX at path: \(path)")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-c", "import mlx.core as mx; print(mx.__version__)"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if process.terminationStatus == 0 && !output.isEmpty {
                print("[MLX Check] Found MLX version: \(output)")
                return (true, output)
            }

            // check for error
            let errorData = pipe.fileHandleForReading.readDataToEndOfFile()
            let errorOutput = String(data: errorData, encoding: .utf8) ?? ""
            if !errorOutput.isEmpty {
                print("[MLX Check] Error output: \(errorOutput)")
            }

        } catch {
            print("[MLX Check] Failed to run process: \(error)")
        }

        print("[MLX Check] MLX not found at path: \(path)")
        return (false, nil)
    }

    /// Runs an MLX check for each interpreter and returns updated copies with results filled in.
    public func checkMLXForInterpreters(_ interpreters: [PythonInterpreter]) -> [PythonInterpreter] {
        return interpreters.map { interpreter in
            let (available, version) = checkMLX(at: interpreter.resolvedExecutablePath)
            return interpreter.withMLXInfo(available: available, version: version)
        }
    }

    /// Convenience that calls ``discover()`` then ``checkMLXForInterpreters(_:)`` in one step.
    public func discoverWithMLX() -> [PythonInterpreter] {
        let interpreters = discover()
        return checkMLXForInterpreters(interpreters).sorted().reversed()
    }
}
