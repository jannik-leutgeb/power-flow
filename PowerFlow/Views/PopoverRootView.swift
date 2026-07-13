import SwiftUI

struct PopoverRootView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSettings = false

    var body: some View {
        VStack(spacing: 12) {
            header

            if showsSettings {
                SettingsView()
                    .transition(.blurReplace)
            } else {
                content
                    .transition(.blurReplace)
            }
        }
        .padding(12)
        .frame(width: 372)
        .task { model.refreshNow() }
        .animation(.snappy(duration: 0.25), value: showsSettings)
    }

    @ViewBuilder private var content: some View {
        let isValid = model.snapshot?.isValid ?? true

        SankeyView(snapshot: model.snapshot, interval: model.settings.updateInterval)
            .frame(height: 208)
            .opacity(isValid ? 1 : 0.45)

        if !isValid {
            Label("Settling after wake…", systemImage: "hourglass")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let snapshot = model.snapshot {
            StatsSectionsView(snapshot: snapshot)
                .opacity(isValid ? 1 : 0.45)
        }
    }

    private var header: some View {
        HStack {
            Label {
                Text(verbatim: "Power Flow")
            } icon: {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.yellow)
            }
            .font(.headline)

            Spacer()

            Button {
                showsSettings.toggle()
            } label: {
                Image(systemName: showsSettings ? "xmark" : "gear")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 22, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Text("Settings"))
            .accessibilityLabel(Text("Settings"))
        }
    }
}
