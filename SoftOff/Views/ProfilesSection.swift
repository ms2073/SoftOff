import SwiftUI

struct ProfilesSection: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var isNaming = false
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PROFILES")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)

            ForEach(appModel.profiles.profiles) { profile in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(profile.name)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        if profile.applyOnConnect {
                            Text("Apply on connect")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if profile.applyOnConnect {
                        Image(systemName: "bolt.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("Applies when matching displays connect")
                    }

                    Button("Apply") {
                        appModel.applyProfile(profile)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .contextMenu {
                    Button(profile.applyOnConnect ? "Don’t apply on connect" : "Apply on connect") {
                        appModel.profiles.toggleApplyOnConnect(profile)
                    }
                    Button("Delete", role: .destructive) {
                        appModel.profiles.delete(profile)
                    }
                }
            }

            if isNaming {
                HStack {
                    TextField("Profile name", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                    Button("Save", action: save)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancel") {
                        isNaming = false
                        newName = ""
                    }
                    .controlSize(.small)
                }
            } else {
                Button {
                    isNaming = true
                    newName = ""
                } label: {
                    Label("Save current as profile…", systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        appModel.saveCurrentProfile(name: name)
        isNaming = false
        newName = ""
    }
}
