import Cocoa

// One program: started as `logbook` or with arguments it is the command line, otherwise the menu bar app.
let arguments = CommandLine.arguments
if arguments.count > 1 || (arguments[0] as NSString).lastPathComponent == "logbook" {
    exit(cli(Array(arguments.dropFirst())))
}
do {
    let app = App(try Store(), .keychain, SystemCalendars())
    NSApplication.shared.delegate = app
    NSApplication.shared.run()
} catch {
    let alert = NSAlert()
    alert.messageText = "Logbook cannot open its database."
    alert.informativeText = error.localizedDescription
    alert.runModal()
    exit(1)
}
