import SwiftUI

struct PowerFlowApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView()
                .environment(model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Menu bar content: static SF symbol by default, live watts text when enabled.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        if let text = model.menuBarText {
            Text(text)
                .monospacedDigit()
        } else {
            Image(systemName: "bolt.fill")
        }
    }
}
