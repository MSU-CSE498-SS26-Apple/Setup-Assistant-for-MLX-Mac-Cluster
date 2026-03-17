//
//  ThunderboltMonitor.swift
//  ClusterSetupAssistant
//

import Foundation
import SystemConfiguration

final class ThunderboltMonitor {
    
    var onChange: (([TBPort]) -> Void)?

    private var store: SCDynamicStore?
    private var runLoopSource: CFRunLoopSource?

    // Task triggered by SCDynamicStore link events
    private var pendingTask: Task<Void, Never>?
    // Background polling loop
    private var pollTask: Task<Void, Never>?

    // Last known state. polling only fires onChange when this changes
    private var lastKnownPorts: [TBPort]? = nil

    /// How often to poll when no link event has fired
    private let pollInterval: Duration = .seconds(3)

    init(onChange: @escaping ([TBPort]) -> Void) {
        self.onChange = onChange
    }

    func start() {
        var ctx = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: SCDynamicStoreCallBack = { _, _, info in
            guard let info else { return }
            Unmanaged<ThunderboltMonitor>.fromOpaque(info)
                .takeUnretainedValue()
                .portStateChanged()
        }

        if let store = SCDynamicStoreCreate(nil, "ThunderboltMonitor" as CFString, callback, &ctx) {
            let patterns = ["State:/Network/Interface/.*/Link"] as CFArray
            SCDynamicStoreSetNotificationKeys(store, nil, patterns)

            if let source = SCDynamicStoreCreateRunLoopSource(nil, store, 0) {
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
                self.runLoopSource = source
            }
            self.store = store
            print("[ThunderboltMonitor] SCDynamicStore watching interface link changes")
        } else {
            print("[ThunderboltMonitor] Failed to create SCDynamicStore — relying on polling only")
        }

        // polling loop
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.pollInterval ?? .seconds(3))
                guard !Task.isCancelled, let self else { break }
                await self.scanAndNotifyIfChanged()
            }
        }

        print("[ThunderboltMonitor] Started (SCDynamicStore + \(Int(pollInterval.components.seconds))s polling)")

        // Initial scan
        portStateChanged()
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = nil
        }
        store = nil
        pendingTask?.cancel()
        pendingTask = nil
        pollTask?.cancel()
        pollTask = nil
        print("[ThunderboltMonitor] Stopped")
    }

    // Called by SCDynamicStore on link events. events merged into one
    func portStateChanged() {
        print("[ThunderboltMonitor] Link event received")
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await self.scanAndNotifyIfChanged()
        }
    }

    // Runs system_profiler and fires onChange when ports get changed
    private func scanAndNotifyIfChanged() async {
        let ports = (try? ThunderboltDiscovery.discoverLocalPorts()) ?? []

        guard ports != lastKnownPorts else { return }
        lastKnownPorts = ports

        print("[ThunderboltMonitor] Change detected — \(ports.count) port(s), \(ports.filter { $0.connectedToUUID != nil }.count) connected")

        await MainActor.run {
            self.onChange?(ports)
        }
    }

    deinit {
        stop()
    }
}
