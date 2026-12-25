import AppKit
import SwiftUI
let suite = "wifi-throttle-tests"
let d = UserDefaults(suiteName: suite)!
d.removePersistentDomain(forName: suite)
let m = ThrottleModel(defaults: d)
m.connect(to: "Office"); precondition(m.limit.stateLine == "off\n")
m.connect(to: "Home"); precondition(m.limit.stateLine == "off\n")
m.edit { $0 = Limit(enabled: true, down: 5000, up: 2000) }
m.connect(to: "Office"); precondition(m.limit.down == 1776)
m.connect(to: nil); precondition(m.limit.stateLine == "off\n")
m.connect(to: "Home"); precondition(m.limit.stateLine == "on 5000 2000\n")
m.setApplied("on\n"); precondition(m.applied == nil)
m.setApplied("on 5000 2000\n"); precondition(m.status == "제한 적용됨")
m.sampleTraffic(interface: "en0"); Thread.sleep(forTimeInterval: 1); m.sampleTraffic(interface: "en0")

guard CommandLine.arguments.count > 1 else { print("model tests ok"); exit(0) }
let path = CommandLine.arguments[1]
_ = NSApplication.shared
let v = NSHostingView(rootView: ThrottleView(model: m) {}.background(Color(nsColor: .windowBackgroundColor)))
v.frame = NSRect(origin: .zero, size: v.fittingSize)
let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false); w.contentView = v
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
print("wrote \(path)")
