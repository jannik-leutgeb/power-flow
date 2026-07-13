import SwiftUI

/// Inline settings shown in the popover (agent apps have no reliable settings window).
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    private static let intervals: [TimeInterval] = [0.5, 1, 2, 5]

    var body: some View {
        @Bindable var settings = model.settings

        VStack(alignment: .leading, spacing: 10) {
            GlassEffectContainer(spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    settingsCard {
                        Text("Update interval")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Update interval", selection: $settings.updateInterval) {
                            ForEach(Self.intervals, id: \.self) { interval in
                                Text(Formatters.seconds(interval)).tag(interval)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .onChange(of: settings.updateInterval) {
                            model.intervalDidChange()
                        }
                    }

                    settingsCard {
                        Text("Menu bar icon")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Menu bar icon", selection: $settings.menuBarDisplay) {
                            Text("Symbol").tag(MenuBarDisplayMode.symbol)
                            Text("Live watts").tag(MenuBarDisplayMode.liveWatts)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        Picker("Metric", selection: $settings.liveWattsMetric) {
                            Text("System power").tag(LiveWattsMetric.systemPower)
                            Text("Net battery power").tag(LiveWattsMetric.batteryNet)
                        }
                        .disabled(settings.menuBarDisplay != .liveWatts)
                    }

                    settingsCard {
                        Text("Visible groups")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Toggle("Charge", isOn: $settings.showChargeGroup)
                        Toggle("Power", isOn: $settings.showPowerGroup)
                        Toggle("Health", isOn: $settings.showHealthGroup)
                    }
                }
            }

            HStack {
                Text(verbatim: appVersion)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit Power Flow") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.glass)
            }
            .padding(.top, 2)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    @ViewBuilder
    private func settingsCard(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        return "Power Flow \(version)"
    }
}
