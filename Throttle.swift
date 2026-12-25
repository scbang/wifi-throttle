import CoreWLAN
import SwiftUI

struct Limit: Equatable {
    var enabled: Bool
    var down: Int
    var up: Int

    static let range = 100.0...200_000.0

    // 1776 + 444 Kbit/s is 1 GB per hour.
    static let initial = Limit(enabled: false, down: 1776, up: 444)

    var stateLine: String { enabled ? "on \(down) \(up)\n" : "off\n" }
    var gigabytesPerHour: Double { Double(down + up) * 1000 / 8 * 3600 / 1e9 }
}

func rateText(_ kbit: Int) -> String {
    if kbit < 1000 { return "\(kbit) Kbps" }
    let mbit = Double(kbit) / 1000
    return String(format: mbit < 10 ? "%.1f Mbps" : "%.0f Mbps", mbit)
}

final class ThrottleModel: ObservableObject {
    @Published private(set) var ssid: String?
    @Published private(set) var limit = Limit.initial
    @Published private(set) var applied: Limit?
    @Published private(set) var downNow = 0
    @Published private(set) var upNow = 0
    var onEdit: () -> Void = {}

    private let defaults: UserDefaults
    private var lastSample: (time: Date, received: UInt32, sent: UInt32)?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func connect(to newSSID: String?) {
        if ssid != newSSID { ssid = newSSID }
        let stored = newSSID.map(load) ?? Limit(enabled: false, down: limit.down, up: limit.up)
        if limit != stored { limit = stored }
    }

    func edit(_ change: (inout Limit) -> Void) {
        guard let ssid else { return }
        change(&limit)
        var networks = defaults.dictionary(forKey: "networks") ?? [:]
        networks[ssid] = [limit.enabled ? 1 : 0, limit.down, limit.up]
        defaults.set(networks, forKey: "networks")
        onEdit()
    }

    private func load(_ ssid: String) -> Limit {
        guard let values = defaults.dictionary(forKey: "networks")?[ssid] as? [Int], values.count == 3,
              Limit.range.contains(Double(values[1])), Limit.range.contains(Double(values[2]))
        else { return .initial }
        return Limit(enabled: values[0] == 1, down: values[1], up: values[2])
    }

    func setApplied(_ line: String?) {
        let parts = (line ?? "").split(whereSeparator: \.isWhitespace)
        var value: Limit?
        if parts.count == 3, parts[0] == "on", let down = Int(parts[1]), let up = Int(parts[2]) {
            value = Limit(enabled: true, down: down, up: up)
        }
        if applied != value { applied = value }
    }

    func sampleTraffic(interface: String) {
        guard let (received, sent) = interfaceBytes(interface) else { return }
        let now = Date()
        if let last = lastSample {
            let seconds = now.timeIntervalSince(last.time)
            guard seconds >= 0.5 else { return }
            // The kernel counters are 32-bit and wrap.
            if seconds < 5 {
                downNow = Int(Double(received &- last.received) * 8 / 1000 / seconds)
                upNow = Int(Double(sent &- last.sent) * 8 / 1000 / seconds)
            }
        }
        lastSample = (now, received, sent)
    }

    private func interfaceBytes(_ name: String) -> (UInt32, UInt32)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let item = entry?.pointee else { break }
            if item.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: item.ifa_name) == name,
               let data = item.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                return (data.ifi_ibytes, data.ifi_obytes)
            }
        }
        return nil
    }

    var status: String {
        guard ssid != nil else { return "Wi‑Fi 이름을 읽을 수 없어 제한하지 않음" }
        if limit.enabled { return applied == limit ? "제한 적용됨" : "적용 중…" }
        return applied == nil ? "제한 없음" : "해제 중…"
    }
}

struct ThrottleView: View {
    @ObservedObject var model: ThrottleModel
    var quit: () -> Void

    private let presets: [(name: String, down: Int, up: Int)] = [
        ("1GB/h", 1776, 444), ("5M", 5000, 2000), ("20M", 20000, 5000), ("50M", 50000, 20000),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.ssid ?? "Wi‑Fi 연결 안 됨").font(.headline).lineLimit(1)
                    Text(model.status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("속도 제한", isOn: Binding(get: { model.limit.enabled },
                                              set: { on in model.edit { $0.enabled = on } }))
                    .toggleStyle(.switch).labelsHidden()
            }
            Group {
                row("다운로드", "arrow.down", now: model.downNow, \.down)
                row("업로드", "arrow.up", now: model.upNow, \.up)
                HStack {
                    ForEach(presets, id: \.name) { preset in
                        Button(preset.name) {
                            model.edit { $0 = Limit(enabled: true, down: preset.down, up: preset.up) }
                        }
                    }
                }
                .controlSize(.small)
            }
            Divider()
            HStack {
                Text(String(format: "계속 최대로 쓰면 시간당 약 %.1fGB", model.limit.gigabytesPerHour))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("종료", action: quit).controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private func row(_ title: String, _ icon: String, now: Int, _ key: WritableKeyPath<Limit, Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(rateText(model.limit[keyPath: key])).monospacedDigit().bold()
            }
            // Logarithmic, so slow rates get as much travel as fast ones.
            Slider(value: Binding(
                get: { log10(Double(model.limit[keyPath: key])) },
                set: { position in
                    let raw = pow(10, position)
                    let step = pow(10, floor(log10(raw)) - 1)
                    let rate = min(max((raw / step).rounded() * step, Limit.range.lowerBound), Limit.range.upperBound)
                    if Int(rate) != model.limit[keyPath: key] { model.edit { $0[keyPath: key] = Int(rate) } }
                }), in: log10(Limit.range.lowerBound)...log10(Limit.range.upperBound))
                .accessibilityLabel(title)
            Text("현재 사용 \(rateText(now))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .disabled(model.ssid == nil)
    }
}
