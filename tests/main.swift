import AppKit
import SwiftUI
let suite = "wifi-throttle-tests"
let d = UserDefaults(suiteName: suite)!
d.removePersistentDomain(forName: suite)
precondition(ThrottleModel(defaults: d).language == .system)
ThrottleModel(defaults: d).setLanguage(.english)
let m = ThrottleModel(defaults: d)
precondition(m.language == .english && m.t("가", "a") == "a")
m.setLanguage(.korean)
m.connect(to: "Office"); precondition(m.limit.stateLine == "off\n")
m.connect(to: "Home"); precondition(m.limit.stateLine == "off\n")
m.edit { $0 = Limit(enabled: true, down: 5000, up: 2000) }
m.connect(to: "Office"); precondition(m.limit.down == 1776)
m.connect(to: nil); precondition(m.limit.stateLine == "off\n")
m.connect(to: "Home"); precondition(m.limit.stateLine == "on 5000 2000\n")
// Editing a network that is not connected must not touch the active limit.
m.add("Cafe"); precondition(!m.isEditingConnected && m.limit.enabled)
m.edit { $0.down = 9000 }
precondition(m.active.stateLine == "on 5000 2000\n" && m.status == "연결되면 제한 적용")
m.connect(to: "Home"); precondition(m.editing == "Cafe")
m.connect(to: "Cafe"); precondition(m.active.down == 9000)
m.remove("Cafe"); precondition(m.active.stateLine == "off\n" && !m.savedNetworks.contains("Cafe"))
m.add(""); m.add(String(repeating: "가", count: 11)); precondition(m.editing == "Cafe")
m.connect(to: "Home"); precondition(m.editing == "Home" && m.active.stateLine == "on 5000 2000\n")
m.setApplied("on\n"); precondition(m.applied == nil)
m.setApplied("on 5000 2000\n"); precondition(m.status == "제한 적용됨")
m.sampleTraffic(interface: "en0"); Thread.sleep(forTimeInterval: 1); m.sampleTraffic(interface: "en0")

guard CommandLine.arguments.count > 1 else { print("model tests ok"); exit(0) }
let path = CommandLine.arguments[1]
_ = NSApplication.shared
if CommandLine.arguments.count > 2 { m.add("Cafe"); m.adding = true; m.setLanguage(.english) }
let v = NSHostingView(rootView: ThrottleView(model: m) {}.background(Color(nsColor: .windowBackgroundColor)))
v.frame = NSRect(origin: .zero, size: v.fittingSize)
let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false); w.contentView = v
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
print("wrote \(path)")
