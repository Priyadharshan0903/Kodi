import AppKit

#if !SELF_CHECK
    @main
    struct Main {
        @MainActor static func main() {
            let previewDirectory: String?
            do { previewDirectory = try PreviewRenderer.requestedDirectory(in: CommandLine.arguments) } catch
            {
                fputs("\(error.localizedDescription)\n", stderr)
                exit(2)
            }
            let application = NSApplication.shared
            let delegate: NSObject & NSApplicationDelegate
            if let previewDirectory {
                delegate = PreviewApplicationDelegate(directory: previewDirectory)
            } else {
                delegate = AppController()
            }
            application.delegate = delegate
            application.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate) { application.run() }
        }
    }
#endif
