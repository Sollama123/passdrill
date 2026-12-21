import Cocoa

let app = NSApplication.shared
let delegate = PassdrillApp()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
