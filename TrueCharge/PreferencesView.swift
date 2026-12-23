import SwiftUI
import AppKit

struct PreferencesView: View {
    @ObservedObject var preferences: Preferences

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "True Charge"
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? ""
    }

    private var appIcon: NSImage {
        NSImage(named: NSImage.applicationIconName)
            ?? NSApp.applicationIconImage
            ?? NSImage()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(appName)
                        .font(.title2.weight(.semibold))
                    Text(appVersion.isEmpty ? "Version unavailable" : "Version \(appVersion)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            Divider()

            Text("Display Mode")
                .font(.headline)

            Picker("Display Mode", selection: $preferences.displayMode) {
                ForEach(ChargeDisplayMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            Divider()

            Toggle("Show percentage in menu bar", isOn: $preferences.showPercentage)

            Toggle("Launch at login", isOn: $preferences.launchAtLogin)

            if let error = preferences.launchAtLoginError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            Link(destination: URL(string: "https://mriziq.com")!) {
                HStack(spacing: 4) {
                    Text("Learn about the developer")
                    Image(systemName: "arrow.up.right.square")
                        .font(.caption)
                }
            }
            .font(.callout)
            .accessibilityLabel("Learn about the developer at mriziq.com")
        }
        .padding(20)
        .frame(width: 360, alignment: .leading)
    }
}

@MainActor
final class PreferencesWindowController: NSWindowController {
    init(preferences: Preferences) {
        let hostingController = NSHostingController(rootView: PreferencesView(preferences: preferences))
        let window = NSWindow(contentViewController: hostingController)
        window.title = "True Charge Preferences"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
