import AppKit

if CommandLine.arguments.contains("--dump") {
    Diagnostics.dump()
    exit(0)
}

if let flag = CommandLine.arguments.firstIndex(of: "--ask"), CommandLine.arguments.count > flag + 1 {
    Diagnostics.ask(CommandLine.arguments[flag + 1], showPrompt: CommandLine.arguments.contains("--show-prompt"))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
