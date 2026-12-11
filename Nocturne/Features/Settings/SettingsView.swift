import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NightSessionController.self) private var session
    @Environment(\.modelContext) private var context
    @Query(sort: \Night.start, order: .reverse) private var nights: [Night]

    @State private var usedBytes: Int64 = 0
    @State private var exportURL: URL?
    @State private var isExporting = false
    @State private var exportError: String?
    @State private var confirmDeleteAll = false
    @State private var speechNote: String?

    private static let retentionOptions = [7, 14, 30, 60, 90, 0]

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                ForEach(SoundCategory.allCases) { category in
                    CategorySettingRow(category: category)
                }
            } header: {
                sectionHeader("Sounds to detect")
            } footer: {
                Text("Gentle catches fewer, clearer sounds; keen catches more. Thresholds also adapt to your room's noise during the first minute of each night.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { settings.transcriptionEnabled },
                    set: { newValue in Task { await setTranscription(newValue) } }
                )) {
                    Label("Transcribe sleep talking", systemImage: "text.quote")
                }
                Picker(selection: $settings.transcriptionLanguage) {
                    ForEach(TranscriptionService.supportedLanguages, id: \.id) { language in
                        Text(language.name).tag(language.id)
                    }
                } label: {
                    Label("Language", systemImage: "globe")
                }
                .disabled(!settings.transcriptionEnabled)
            } header: {
                sectionHeader("Sleep talking")
            } footer: {
                Text(speechNote ?? L("Transcription runs entirely on this iPhone. If on-device recognition isn't available for the language, Nocturne simply skips it."))
            }

            Section {
                Toggle(isOn: $settings.winterTheme.animation(.calm)) {
                    Label("Winter theme", systemImage: "snowflake")
                }
            } header: {
                sectionHeader("Appearance")
            } footer: {
                Text("Soft snowfall, frost and sparkles. Turn off for a neutral night theme.")
            }

            Section {
                Picker(selection: $settings.retentionDays) {
                    ForEach(Self.retentionOptions, id: \.self) { days in
                        Text(days == 0 ? L("Forever") : L("\(days) days")).tag(days)
                    }
                } label: {
                    Label("Keep clips", systemImage: "clock.arrow.circlepath")
                }
                LabeledContent {
                    Text(Format.bytes(usedBytes)).font(.numeric(.body, weight: .regular))
                } label: {
                    Label("Clips on this iPhone", systemImage: "internaldrive")
                }
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Share export (.zip)", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        Task { await export() }
                    } label: {
                        Label(isExporting ? L("Preparing export…") : L("Export all clips"), systemImage: "archivebox")
                    }
                    .disabled(isExporting)
                }
                if let exportError {
                    Text(exportError).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                Button(role: .destructive) {
                    confirmDeleteAll = true
                } label: {
                    Label("Delete all data", systemImage: "trash")
                }
                .disabled(session.isActive)
            } header: {
                sectionHeader("Storage")
            } footer: {
                Text("Favorites are kept past the retention period. Older clips are removed automatically.")
            }

            Section {
                Button {
                    Task { await DemoMode.ensureDemoNight(in: context); refreshUsage() }
                } label: {
                    Label("Load demo nights", systemImage: "sparkles")
                }
                Button {
                    DemoMode.removeDemoData(in: context)
                    refreshUsage()
                } label: {
                    Label("Remove demo nights", systemImage: "xmark.circle")
                }
            } header: {
                sectionHeader("Demo")
            } footer: {
                Text("A synthetic fortnight with generated tones — no real recordings — so you can explore every screen.")
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Everything stays on this device", systemImage: "lock.shield")
                        .font(.headline)
                        .foregroundStyle(Palette.gold)
                    Text("Nocturne has no accounts, no servers, no analytics and makes no network requests. Sound analysis and transcription run on this iPhone. Clips are stored in the app's private storage, excluded from iCloud backup, and leave the device only when you share or export them.")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                LabeledContent("Version", value: Self.versionString)
            } header: {
                sectionHeader("Privacy")
            }
        }
        .scrollContentBackground(.hidden)
        .background(NightBackground())
        .navigationTitle("Settings")
        .onAppear(perform: refreshUsage)
        .onChange(of: settings.retentionDays) { _, days in
            DataMaintenance.applyRetention(days: days, in: context)
            refreshUsage()
        }
        .confirmationDialog("Delete all nights and clips?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                DataMaintenance.deleteEverything(in: context)
                exportURL = nil
                refreshUsage()
            }
        } message: {
            Text("This removes every night, clip and transcript from this iPhone. It cannot be undone.")
        }
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.editorial(.subheadline, weight: .semibold))
            .foregroundStyle(Palette.gold.opacity(0.9))
            .textCase(nil)
    }

    private func refreshUsage() {
        usedBytes = ClipStore.usedBytes()
    }

    private func setTranscription(_ enabled: Bool) async {
        guard enabled else {
            settings.transcriptionEnabled = false
            speechNote = nil
            return
        }
        if await TranscriptionService.requestAuthorization() {
            settings.transcriptionEnabled = true
            speechNote = TranscriptionService.isOnDeviceAvailable(localeIdentifier: settings.resolvedTranscriptionLocale)
                ? nil
                : L("On-device recognition isn't available for this language on this iPhone yet, so clips won't be transcribed.")
        } else {
            settings.transcriptionEnabled = false
            speechNote = L("Speech recognition permission is off. You can enable it in Settings › Privacy › Speech Recognition.")
        }
    }

    private func export() async {
        isExporting = true
        exportError = nil
        defer { isExporting = false }
        do {
            exportURL = try await ExportService.makeArchive(ExportService.items(from: nights))
        } catch {
            exportError = error.localizedDescription
        }
    }

    private static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

private struct CategorySettingRow: View {
    let category: SoundCategory
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { settings.isEnabled(category) },
                set: { settings.setEnabled($0, for: category) }
            )) {
                Label {
                    Text(category.title)
                } icon: {
                    Image(systemName: category.symbol).foregroundStyle(category.color)
                }
            }
            if settings.isEnabled(category) {
                HStack(spacing: 10) {
                    Text("Gentle").font(.caption2).foregroundStyle(Palette.tertiaryText)
                    Slider(value: Binding(
                        get: { settings.sensitivity(for: category) },
                        set: { settings.setSensitivity($0, for: category) }
                    ), in: 0...1)
                    .tint(category.color)
                    .accessibilityLabel("\(category.title) sensitivity")
                    .accessibilityValue("\(Int(settings.sensitivity(for: category) * 100)) percent")
                    Text("Keen").font(.caption2).foregroundStyle(Palette.tertiaryText)
                }
            }
        }
        .animation(.calm, value: settings.isEnabled(category))
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { SettingsView() }
}
