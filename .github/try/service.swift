import AppKit
_ = NSApplication.shared
NSUpdateDynamicServices()
let b = NSPasteboard(name: .init("lcs-try")); b.clearContents()
b.writeObjects([URL(fileURLWithPath: CommandLine.arguments[1]) as NSURL])
print("service answered:", NSPerformService("Add to LCS", b))
