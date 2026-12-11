import SwiftData
import SwiftUI
import UIKit

struct TonightView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NightSessionController.self) private var session
    @Environment(DeviceMonitor.self) private var device
    @Environment(\.modelContext) private var context
    @Environment(\.nocturneTheme) private var theme
    @Query(sort: \Night.start, order: .reverse) private var nights: [Night]

    @Namespace private var glassNamespace
    @State private var isStarting = false
    @State private var startTrigger = 0

    private static let delayOptions = [0, 10, 20, 30, 45, 60]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header

                if NightSessionController.microphoneDenied {
                    NoticeBanner(systemImage: "mic.slash", title: L("Microphone access is off"),
                                 message: L("Nocturne can't listen without it. Everything it hears stays on this iPhone."),
                                 tint: Palette.wine.mix(with: .white, by: 0.3),
                                 actionTitle: L("Open Settings")) { openSystemSettings() }
                }
                if let error = session.error {
                    NoticeBanner(systemImage: "exclamationmark.circle", title: error.title,
                                 message: error.errorDescription ?? "", tint: Palette.wine.mix(with: .white, by: 0.3),
                                 actionTitle: L("Dismiss")) { session.error = nil }
                }
                if device.shouldSuggestPlugging {
                    NoticeBanner(systemImage: "battery.25percent", title: L("Plug in your phone"),
                                 message: L("The battery is at \(Int(device.batteryLevel * 100))%. A full night of listening is easier on a charger."))
                }

                startControl
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                setupCard
                    .disabled(isStarting)
                categoriesCard
                placementTip
                if let last = nights.first(where: { $0.end != nil }) {
                    NavigationLink(value: last) {
                        LastNightCard(night: last)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(NightBackground())
        .navigationDestination(for: Night.self) { ReportView(night: $0) }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.start, trigger: startTrigger)
        .onAppear { device.refresh() }
        .onChange(of: session.isActive) { _, active in
            if !active { withAnimation(.slowMorph) { isStarting = false } }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if theme.isWinter {
                GarlandView(bulbCount: 13)
                    .padding(.horizontal, -20)
                    .padding(.bottom, 4)
            }
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                .font(.caption.weight(.semibold))
                .tracking(1.6)
                .foregroundStyle(Palette.gold.opacity(0.85))
            Text(theme.isWinter ? L("A quiet winter night") : L("Tonight"))
                .font(.editorial(.largeTitle))
                .foregroundStyle(Palette.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text("Nocturne listens only while you sleep, and keeps just the moments that matter.")
                .font(.subheadline)
                .foregroundStyle(Palette.secondaryText)
        }
        .padding(.top, theme.isWinter ? 0 : 24)
    }

    // MARK: Start control (morphs into the status pill)

    private var startControl: some View {
        GlassEffectContainer(spacing: 24) {
            if isStarting {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Palette.gold)
                        .frame(width: 8, height: 8)
                    Text(statusText)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Palette.primaryText)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .glassEffect(.regular.tint(Palette.gold.opacity(0.12)), in: .capsule)
                .glassEffectID("control", in: glassNamespace)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Night started. \(statusText)")
            } else {
                Button(action: startNight) {
                    VStack(spacing: 10) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(Palette.gold)
                            .symbolRenderingMode(.hierarchical)
                        Text("Start night")
                            .font(.editorial(.title2))
                            .foregroundStyle(Palette.primaryText)
                        Text(subtitleForStart)
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryText)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: 140)
                    }
                    .frame(width: 210, height: 210)
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(Palette.gold.opacity(0.10)).interactive(), in: .circle)
                .glassEffectID("control", in: glassNamespace)
                .accessibilityLabel("Start night")
                .accessibilityHint(subtitleForStart)
            }
        }
    }

    private var statusText: String {
        switch session.phase {
        case .waiting(let until): L("Starting at \(Format.time(until))")
        case .calibrating: L("Listening to the room…")
        case .listening: L("Listening")
        case .interrupted: L("Paused")
        case .idle: L("Preparing…")
        }
    }

    private var subtitleForStart: String {
        var parts: [String] = []
        if settings.startDelayMinutes > 0 { parts.append(L("in \(settings.startDelayMinutes) min")) }
        if settings.stopAtWakeTime { parts.append(L("until \(Format.time(settings.nextWakeDate()))")) }
        return parts.isEmpty ? L("Hold the phone near your bed") : parts.joined(separator: " · ")
    }

    private func startNight() {
        startTrigger += 1
        withAnimation(.slowMorph) { isStarting = true }
        let options = NightSessionController.StartOptions(
            delayMinutes: settings.startDelayMinutes,
            stopAt: settings.stopAtWakeTime ? settings.nextWakeDate() : nil,
            notifyAtStop: settings.notifyAtWake
        )
        Task {
            await session.start(options: options, settings: settings, context: context)
            if !session.isActive { withAnimation(.slowMorph) { isStarting = false } }
        }
    }

    // MARK: Setup

    private var setupCard: some View {
        @Bindable var settings = settings
        return GlassCard(title: "Tonight's setup", systemImage: "slider.horizontal.3") {
            VStack(spacing: 16) {
                HStack {
                    Label("Smart start", systemImage: "hourglass")
                        .foregroundStyle(Palette.primaryText)
                    Spacer()
                    Picker("Smart start", selection: $settings.startDelayMinutes) {
                        ForEach(Self.delayOptions, id: \.self) { minutes in
                            Text(minutes == 0 ? L("Off") : L("\(minutes) min")).tag(minutes)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                Divider().overlay(Palette.silver.opacity(0.1))
                Toggle(isOn: $settings.stopAtWakeTime.animation(.calm)) {
                    Label("Stop at wake time", systemImage: "alarm")
                        .foregroundStyle(Palette.primaryText)
                }
                if settings.stopAtWakeTime {
                    DatePicker("Wake time", selection: $settings.wakeTimeBinding, displayedComponents: .hourAndMinute)
                        .foregroundStyle(Palette.secondaryText)
                    Toggle("Gentle notification", isOn: $settings.notifyAtWake)
                        .foregroundStyle(Palette.secondaryText)
                }
                Divider().overlay(Palette.silver.opacity(0.1))
                storageLine
            }
            .font(.subheadline)
        }
    }

    private var storageLine: some View {
        let estimate = ClipStore.estimatedNightBytes()
        return HStack(alignment: .firstTextBaseline) {
            Image(systemName: "internaldrive")
                .foregroundStyle(Palette.gold)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("About \(Format.bytes(estimate.typical))–\(Format.bytes(estimate.busy)) tonight")
                    .foregroundStyle(Palette.primaryText)
                Text(device.hasEnoughSpace ? L("\(Format.bytes(device.availableBytes)) free") :
                        L("Less than 500 MB free — recording will stop early"))
                    .font(.caption)
                    .foregroundStyle(device.hasEnoughSpace ? Palette.secondaryText : Palette.wine.mix(with: .white, by: 0.35))
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private var categoriesCard: some View {
        GlassCard(title: "Listening for", systemImage: "waveform") {
            FlowLayout(spacing: 8) {
                ForEach(SoundCategory.allCases) { category in
                    Button {
                        withAnimation(.calm) { settings.setEnabled(!settings.isEnabled(category), for: category) }
                    } label: {
                        CategoryChip(category: category, isSelected: settings.isEnabled(category), compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(category.title)
                    .accessibilityValue(settings.isEnabled(category) ? L("On") : L("Off"))
                    .accessibilityHint("Double-tap to toggle")
                }
            }
            Text("Fine-tune sensitivity in Settings.")
                .font(.caption)
                .foregroundStyle(Palette.tertiaryText)
        }
    }

    private var placementTip: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "iphone.radiowaves.left.and.right")
                .font(.title2)
                .foregroundStyle(Palette.silver.opacity(0.8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Placement")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.primaryText)
                Text("Set the phone about 1 m from your bed, microphone facing you, ideally on a charger. Nothing needs to stay open — you can lock the screen.")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 26)
        .accessibilityElement(children: .combine)
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

private struct LastNightCard: View {
    let night: Night

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Last night")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.gold)
                Text(Format.nightTitle(night.start))
                    .font(.editorial(.headline))
                    .foregroundStyle(Palette.primaryText)
                Text("\(night.events.count) sounds · \(Format.duration(night.duration))")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                let farts = night.events.count { $0.category == .flatulence }
                if farts > 0 {
                    Label(L("Farts: \(farts)"), systemImage: SoundCategory.flatulence.symbol)
                        .font(.footnote)
                        .foregroundStyle(SoundCategory.flatulence.color)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(Palette.tertiaryText)
                .accessibilityHidden(true)
        }
        .padding(18)
        .glassSurface(cornerRadius: 26, interactive: true)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the morning report")
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { TonightView() }
}
