import AppKit
struct Problem: LocalizedError { let errorDescription: String?; init(_ t: String) { errorDescription = t } }
/// How long each part of looking at a real screenshot takes.
@main struct Main { static func main() {
    let d = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    for n in 0..<3 {
        var out: [String] = []
        func t(_ name: String, _ f: () -> Void) { let a = Date(); f(); out.append(name + String(format: " %.2f", Date().timeIntervalSince(a))) }
        var i: CGImage!, v: Screen!
        t("decode") { i = NSBitmapImageRep(data: d)!.cgImage! }; t("screen") { v = Screen(i, scale: 2) }; t("title") { _ = v.title }; t("rows") { _ = v.rows }
        t("messages") { _ = v.text }; t("mark") { _ = v.mark }; t("heads") { _ = v.heads }; t("moved") { _ = v.moved(from: v) }; t("pics") { _ = v.pics }; t("tagged") { _ = v.tagged }; t("viewer") { _ = v.viewer }
        if n > 0 { print(out.joined(separator: "  ")) }
    }
} }
