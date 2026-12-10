import SwiftData
import SwiftUI

/// One detected sound: waveform, glass player, category chip, details and actions.
struct EventRow: View {
    @Bindable var event: SoundEvent
    var onDelete: () -> Void

    @Environment(ClipPlayer.self) private var player
    @Environment(NightSessionController.self) private var session
    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false
    @State private var favoriteTrigger = 0

    private var isCurrent: Bool { player.isCurrent(event.id) }
    private var isPlaying: Bool { isCurrent && player.isPlaying }
    private var hasClip: Bool { event.clipURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                CategoryChip(category: event.category)
                Spacer()
                Text(Format.time(event.start))
                    .font(.numeric(.subheadline))
                    .foregroundStyle(Palette.primaryText)
            }

            HStack(spacing: 14) {
                playButton
                WaveformView(samples: event.waveform, progress: isCurrent ? player.progress : 0, tint: event.category.color)
                    .frame(height: 38)
                    .contentShape(.rect)
                    .gesture(waveformTapGesture)
            }

            if let transcript = event.transcript {
                Text("“\(transcript)”")
                    .font(.editorial(.callout).italic())
                    .foregroundStyle(Palette.primaryText.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Transcript: \(transcript)")
            }

            HStack(spacing: 12) {
                Text(Format.duration(event.duration))
                    .font(.numeric(.caption, weight: .regular))
                Text("·")
                Text("\(Int(event.confidence * 100))% sure")
                    .font(.numeric(.caption, weight: .regular))
                Spacer()
                if isCurrent { speedMenu }
                favoriteButton
                if hasClip, let url = event.clipURL {
                    ShareLink(item: url, preview: SharePreview("\(event.category.title) · \(Format.time(event.start))")) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share clip")
                }
                Menu {
                    Button("Delete sound", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("More actions")
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
        }
        .padding(18)
        .glassSurface(cornerRadius: 26, tint: isCurrent ? event.category.color.opacity(0.08) : nil)
        .animation(.calm, value: isCurrent)
        .sensoryFeedback(.selection, trigger: favoriteTrigger)
        .confirmationDialog("Delete this sound?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: onDelete)
        } message: {
            Text("The clip will be removed from this iPhone.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(event.category.title) at \(Format.time(event.start)), \(Format.duration(event.duration))")
    }

    private var playButton: some View {
        Button {
            player.toggle(id: event.id, url: event.clipURL, allowSessionChange: !session.isActive || session.isDemoSession)
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.title3)
                .frame(width: 30, height: 30)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .disabled(!hasClip)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
        .accessibilityHint(hasClip ? "" : "This clip is no longer on the device")
    }

    private var speedMenu: some View {
        Menu {
            ForEach(ClipPlayer.rates, id: \.self) { rate in
                Button {
                    player.rate = rate
                } label: {
                    if player.rate == rate { Label(rateLabel(rate), systemImage: "checkmark") } else { Text(rateLabel(rate)) }
                }
            }
        } label: {
            Text(rateLabel(player.rate))
                .font(.numeric(.caption))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .glassSurface(in: Capsule())
        }
        .accessibilityLabel("Playback speed \(rateLabel(player.rate))")
    }

    private var favoriteButton: some View {
        Button {
            event.isFavorite.toggle()
            try? context.save()
            favoriteTrigger += 1
        } label: {
            Image(systemName: event.isFavorite ? "star.fill" : "star")
                .foregroundStyle(event.isFavorite ? Palette.gold : Palette.secondaryText)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(event.isFavorite ? "Remove from favorites" : "Add to favorites")
    }

    private var waveformTapGesture: some Gesture {
        SpatialTapGesture().onEnded { _ in
            if !isCurrent {
                player.toggle(id: event.id, url: event.clipURL, allowSessionChange: !session.isActive || session.isDemoSession)
            }
        }
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "1×" : rate == 0.5 ? "0.5×" : rate == 1.5 ? "1.5×" : "2×"
    }
}
