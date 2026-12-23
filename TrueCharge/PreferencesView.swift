import SwiftUI
import AppKit

struct PreferencesView: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
        }
        .padding(20)
        .frame(width: 340, alignment: .leading)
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
