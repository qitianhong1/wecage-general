import SwiftUI

/// What the assistant did, day by day. Numbers only, no messages; kept on this Mac.
struct Stats: Codable {
    struct Day: Codable {
        var sent = 0, mentions = 0, ignored = 0, held = 0, passed = 0, looked = 0, tokens = 0
        var timed = 0, seconds = 0.0 // automatic replies: how many, and how long they took together
        var groups: [String: Int] = [:]
        var skipped: Int? // since 0.1.12: new messages without an @, not sent to DeepSeek
        var average: Int? { timed > 0 ? max(1, Int((seconds / Double(timed)).rounded())) : nil }
    }
    enum Range: String, CaseIterable { case today = "今天", week = "近 7 天", all = "全部" }
    var days: [String: Day] = [:]

    static func key(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
    mutating func add(_ now: Date = Date(), _ change: (inout Day) -> Void) {
        change(&days[Stats.key(now), default: Day()])
        if days.count > 400, let old = days.keys.min() { days[old] = nil }
    }
    func last(_ n: Int, _ now: Date = Date()) -> [(date: Date, day: Day)] {
        (0..<n).reversed().map { let d = Calendar.current.date(byAdding: .day, value: -$0, to: now)!; return (d, days[Stats.key(d)] ?? Day()) }
    }
    func total(_ r: Range, _ now: Date = Date()) -> Day {
        let list = r == .all ? Array(days.values) : last(r == .today ? 1 : 7, now).map(\.day)
        return list.reduce(into: Day()) { a, b in
            a.sent += b.sent; a.mentions += b.mentions; a.ignored += b.ignored; a.held += b.held; a.passed += b.passed
            a.looked += b.looked; a.tokens += b.tokens; a.timed += b.timed; a.seconds += b.seconds
            a.skipped = (a.skipped ?? 0) + (b.skipped ?? 0)
            a.groups.merge(b.groups, uniquingKeysWith: +)
        }
    }
    static func load() -> Stats {
        UserDefaults.standard.data(forKey: "reply.stats").flatMap { try? JSONDecoder().decode(Stats.self, from: $0) } ?? Stats()
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "reply.stats") } }
}

struct StatsView: View {
    @ObservedObject var m: Assistant
    @Environment(\.colorScheme) private var scheme
    private var blue: Color { scheme == .dark ? Color(red: 0x33 / 255, green: 0x8c / 255, blue: 0xed / 255) : Color(red: 0x25 / 255, green: 0x7d / 255, blue: 0xe0 / 255) }

    var body: some View {
        let t = m.stats.total(m.range)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("", selection: $m.range) { ForEach(Stats.Range.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3), spacing: 10) {
                    tile("已回复", "\(t.sent)", "条", "真正发到群里的条数")
                    tile("收到 @我", "\(t.mentions)", "条", "识别出的、@ 你的消息")
                    tile("平均用时", t.average.map { "\($0)" } ?? "—", t.average == nil ? "" : "秒", "自动回复从看到消息到发出")
                    tile("敏感已忽略", "\(t.ignored)", "条", "涉及钱、承诺或敏感话题")
                    tile("联网查询", "\(t.looked)", "次", "为回答问题搜索了几次")
                    tile("看过不用回", "\(t.passed)", "次", "读了新消息，判断不需要回")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("最近 7 天每天回复").font(.headline)
                    chart(m.stats.last(7))
                }
                if !t.groups.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("各群回复").font(.headline)
                        ForEach(t.groups.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(12), id: \.key) { g in
                            HStack { Text(g.key).lineLimit(1); Spacer(); Text("\(g.value) 条").monospacedDigit().foregroundStyle(.secondary) }.font(.callout)
                        }
                    }
                }
                Text("DeepSeek 用量：\(t.tokens < 10000 ? "\(t.tokens)" : String(format: "%.1f 万", Double(t.tokens) / 10000)) token。\((t.skipped ?? 0) > 0 ? "有 \(t.skipped ?? 0) 次新消息里没有 @，在本机跳过，没有用到 DeepSeek。" : "")数据只保存在这台 Mac，从 0.1.8 开始统计。")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tile(_ label: String, _ value: String, _ unit: String, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 24, weight: .semibold))
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8)).help(help)
            .accessibilityElement(children: .combine)
    }

    private func chart(_ days: [(date: Date, day: Stats.Day)]) -> some View {
        let top = max(1, days.map(\.day.sent).max() ?? 1), f = DateFormatter(); f.dateFormat = "M/d"
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    VStack(spacing: 3) {
                        Spacer(minLength: 0)
                        if d.day.sent > 0 { Text("\(d.day.sent)").font(.caption).foregroundStyle(.secondary) }
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(blue)
                            .frame(width: 22, height: d.day.sent == 0 ? 0 : max(3, 96 * CGFloat(d.day.sent) / CGFloat(top)))
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                        .help("\(f.string(from: d.date))：回复 \(d.day.sent) 条，忽略敏感 \(d.day.ignored) 条")
                        .accessibilityElement().accessibilityLabel("\(f.string(from: d.date))，回复 \(d.day.sent) 条")
                }
            }.frame(height: 118)
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    Text(i == days.count - 1 ? "今天" : f.string(from: d.date)).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }.padding(.top, 4)
        }
    }
}
