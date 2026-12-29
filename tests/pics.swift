import AppKit
struct Problem: LocalizedError { let errorDescription: String?; init(_ t: String) { errorDescription = t } }
/// Which pictures are found in real screenshots.
@main struct Main { static func main() { for f in CommandLine.arguments.dropFirst() {
    let v = Screen(NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: f)))!.cgImage!, scale: 2)
    if CommandLine.arguments.count == 2 { Swift.print("frame", v.rgb(222, 1299), v.rgb(1048, 480), "side", v.rgb(40, 1299)) }
    print(f, v.viewer.map { "viewer \($0)" } ?? "", v.pics.map { "\(Int($0.box.minX)),\(Int($0.box.minY)) \(Int($0.box.width))x\(Int($0.box.height)) \($0.look % 1000)" })
    if let t = v.tagged { try! NSBitmapImageRep(cgImage: t).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "t_" + f)) }
} } }
