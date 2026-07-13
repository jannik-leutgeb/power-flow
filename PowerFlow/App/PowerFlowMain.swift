import Foundation

@main
enum PowerFlowMain {
    static func main() async {
        if CommandLine.arguments.contains("--cli") {
            // Headless data-layer verification (Phase 1 acceptance).
            // Async main keeps the main actor serviced (needed by ImageRenderer).
            await PowerCLI.run()
        } else {
            PowerFlowApp.main()
        }
    }
}
