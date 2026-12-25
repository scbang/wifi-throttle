import AppKit
import Combine
import CoreLocation
import CoreWLAN
import SwiftUI

private let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as! String
private let support = URL(fileURLWithPath: "/Library/Application Support/\(appName)", isDirectory: true)
private let stateFile = support.appendingPathComponent("user-state/state")
private let diagnosticFile = support.appendingPathComponent("user-state/diagnostic")
private let appliedFile = support.appendingPathComponent("applied")

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, CLLocationManagerDelegate, CWEventDelegate {
    private let locationManager = CLLocationManager()
    private let wifiClient = CWWiFiClient.shared()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model = ThrottleModel()
    private var heartbeat: Timer?
    private var liveUpdate: Timer?
    private var pendingWrite: DispatchWorkItem?
    private var appliedChange: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.delegate = self
        let content = NSHostingController(rootView: ThrottleView(model: model) { NSApp.terminate(nil) })
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content

        model.onEdit = { [weak self] in self?.scheduleWrite() }
        appliedChange = model.$applied.combineLatest(model.$language).sink { [weak self] applied, language in
            self?.statusItem.button?.title = applied.map { "Wi‑Fi ↓\(rateText($0.down))" }
                ?? language.text("Wi‑Fi 제한", "Wi‑Fi Limit")
        }

        locationManager.delegate = self
        locationManager.requestWhenInUseAuthorization()
        wifiClient.delegate = self
        try? wifiClient.startMonitoringEvent(with: .ssidDidChange)
        try? wifiClient.startMonitoringEvent(with: .linkDidChange)

        refresh()
        heartbeat = repeating(every: 5) { [weak self] in self?.refresh() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pendingWrite?.cancel()
        try? "off\n".write(to: stateFile, atomically: true, encoding: .utf8)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { refresh() }

    // CoreWLAN delivers events off the main thread.
    func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async { self.refresh() }
    }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async { self.refresh() }
    }

    func popoverDidClose(_ notification: Notification) {
        liveUpdate?.invalidate()
        liveUpdate = nil
        model.select(model.ssid)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        refresh()
        updateLive()
        liveUpdate?.invalidate()
        liveUpdate = repeating(every: 1) { [weak self] in self?.updateLive() }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }

    // Common modes keep the state file fresh while a slider is being dragged.
    private func repeating(every interval: TimeInterval, _ action: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func updateLive() {
        readApplied()
        model.sampleTraffic(interface: wifiClient.interface()?.interfaceName ?? "en0")
    }

    private func readApplied() {
        let modified = try? FileManager.default.attributesOfItem(atPath: appliedFile.path)[.modificationDate] as? Date
        let fresh = modified.map { Date().timeIntervalSince($0) <= 15 } ?? false
        model.setApplied(fresh ? try? String(contentsOf: appliedFile, encoding: .utf8) : nil)
    }

    private func scheduleWrite() {
        guard pendingWrite == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pendingWrite = nil
            self?.writeState()
        }
        pendingWrite = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func writeState() {
        try? model.active.stateLine.write(to: stateFile, atomically: true, encoding: .utf8)
    }

    private func refresh() {
        let allowed = locationManager.authorizationStatus == .authorizedAlways
        model.connect(to: allowed ? wifiClient.interface()?.ssid() : nil)
        writeState()
        readApplied()
        let applied = model.applied.map { "\($0.down)/\($0.up)" } ?? "off"
        try? "location=\(locationManager.authorizationStatus.rawValue) ssid=\(model.ssid ?? "(nil)") desired=\(model.active.stateLine.dropLast()) applied=\(applied)\n"
            .write(to: diagnosticFile, atomically: true, encoding: .utf8)
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let delegate = AppDelegate()
application.delegate = delegate
application.run()
