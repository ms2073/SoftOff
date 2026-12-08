import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        TabView {
            Form {
                Toggle("Launch at login", isOn: .constant(false))
                    .disabled(true)
                Text("TODO: SMAppService login item")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("Soft-disconnect engine", selection: Binding(
                    get: { appModel.displayService.spiPolicy },
                    set: { appModel.displayService.spiPolicy = $0 }
                )) {
                    ForEach(DisplayService.SPIPolicy.allCases) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .pickerStyle(.segmented)

                if let availability = appModel.softDisconnectUnavailableMessage {
                    Text(availability)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle(
                    "Keep soft-offs across restarts",
                    isOn: Binding(
                        get: { appModel.failSafe.keepAcrossRestarts },
                        set: { appModel.failSafe.keepAcrossRestarts = $0 }
                    )
                )
                Text("Off by default. Permanent config is brittle and should be used carefully.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Toggle(
                    "Restore on quit / crash path",
                    isOn: Binding(
                        get: { appModel.failSafe.restoreOnQuit },
                        set: { appModel.failSafe.restoreOnQuit = $0 }
                    )
                )
                Toggle(
                    "Restore when externals unplug",
                    isOn: Binding(
                        get: { appModel.failSafe.restoreOnUnplug },
                        set: { appModel.failSafe.restoreOnUnplug = $0 }
                    )
                )

                Stepper(
                    value: Binding(
                        get: { appModel.failSafe.riskyAutoRestoreSeconds },
                        set: { appModel.failSafe.riskyAutoRestoreSeconds = $0 }
                    ),
                    in: 5...60,
                    step: 1
                ) {
                    Text("Risky auto-restore timeout: \(appModel.failSafe.riskyAutoRestoreSeconds)s")
                }
            }
            .padding()
            .tabItem { Label("Fail-safe", systemImage: "shield") }

            Form {
                Picker("Open-lid default duration", selection: Binding(
                    get: { appModel.awake.openLidDuration },
                    set: { appModel.awake.openLidDuration = $0 }
                )) {
                    ForEach(AwakeService.OpenLidDuration.allCases) { duration in
                        Text(duration.title).tag(duration)
                    }
                }

                Toggle(
                    "Lid-closed: AC power only",
                    isOn: Binding(
                        get: { appModel.awake.lidClosedACOnly },
                        set: { appModel.awake.lidClosedACOnly = $0 }
                    )
                )

                Stepper(
                    value: Binding(
                        get: { appModel.awake.batteryFloorPercent },
                        set: { appModel.awake.batteryFloorPercent = min(50, max(5, $0)) }
                    ),
                    in: 5...50,
                    step: 5
                ) {
                    Text("Battery floor: \(appModel.awake.batteryFloorPercent)%")
                }

                Stepper(
                    value: Binding(
                        get: { appModel.awake.lidClosedMaxMinutes },
                        set: { appModel.awake.lidClosedMaxMinutes = min(180, max(15, $0)) }
                    ),
                    in: 15...180,
                    step: 15
                ) {
                    Text("Lid-closed max duration: \(appModel.awake.lidClosedMaxMinutes)m")
                }

                Toggle(
                    "Restore normal sleep on quit/crash",
                    isOn: Binding(
                        get: { appModel.awake.restoreSleepOnQuit },
                        set: { appModel.awake.restoreSleepOnQuit = $0 }
                    )
                )

                Text("Lid-closed awake needs a privileged helper (not installed in this build). Open-lid keep-awake uses IOPM assertions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .tabItem { Label("Awake", systemImage: "cup.and.saucer") }

            Form {
                ForEach(appModel.hotkeys.bindings) { binding in
                    HStack {
                        Text(binding.label)
                        Spacer()
                        Picker(binding.label, selection: Binding(
                            get: { binding.keyCode },
                            set: { appModel.setHotkey($0, for: binding.id) }
                        )) {
                            ForEach(HotkeyService.keyOptions) { option in
                                Text("⌃⌥⌘\(option.label)").tag(option.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }
                }

                LabeledContent("Status", value: appModel.hotkeys.isRegistered ? "Registered" : "Unavailable")
                Text("Hotkeys use fixed modifiers (⌃⌥⌘) with remappable letter keys.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .tabItem { Label("Hotkeys", systemImage: "keyboard") }
        }
    }
}
