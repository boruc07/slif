// Shows every format an app put on the clipboard, so we know what formatting we must keep.
// Copy a TEST message first (not a private one), then:  swift run ClipDump
import AppKit

let pasteboard = NSPasteboard.general
for type in pasteboard.types ?? [] {
    let data = pasteboard.data(forType: type) ?? Data()
    print("=== \(type.rawValue) (\(data.count) bytes)")
    if let text = String(data: data, encoding: .utf8), !text.contains("\0") {
        print(text.prefix(4000))
    } else {
        // Chromium's custom data is UTF-16 inside a binary wrapper.
        print(String(decoding: data.withUnsafeBytes { Array($0.bindMemory(to: UInt16.self)) }, as: UTF16.self).prefix(4000))
    }
}
