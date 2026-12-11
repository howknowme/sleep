import AVFoundation
import SwiftUI

/// Three calm steps, ending with the microphone permission rationale.
struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(\.nocturneTheme) private var theme
    @State private var step = 0
    @State private var isRequesting = false
    @Namespace private var namespace

    private struct Page {
        let symbol: String
        let title: String
        let body: String
    }

    private let pages = [
        Page(symbol: "moon.stars",
             title: L("Your nights, gently heard"),
             body: L("Nocturne listens while you sleep and keeps only the moments worth hearing — snoring, sleep talking, a cough at 3 a.m.")),
        Page(symbol: "lock.shield",
             title: L("Everything stays here"),
             body: L("Sounds are recognised on this iPhone. No accounts, no servers, no analytics. Clips are short, and old ones fade away on their own.")),
        Page(symbol: "mic",
             title: L("One permission"),
             body: L("To listen, Nocturne needs the microphone. It is used only while a night is running, and you can stop at any time.")),
    ]

    var body: some View {
        ZStack {
            NightBackground()
            VStack(spacing: 0) {
                if theme.isWinter {
                    GarlandView()
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                }
                Spacer()
                pageContent
                    .id(step)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
                Spacer()
                controls
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
            }
        }
        .animation(.calm, value: step)
    }

    private var pageContent: some View {
        let page = pages[step]
        return VStack(spacing: 22) {
            Image(systemName: page.symbol)
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Palette.gold)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 120, height: 120)
                .glassSurface(in: Circle(), tint: Palette.gold.opacity(0.08))
                .accessibilityHidden(true)
            Text(page.title)
                .font(.editorial(.largeTitle))
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(page.body)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 32)
    }

    private var controls: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Palette.gold : Palette.silver.opacity(0.25))
                        .frame(width: index == step ? 22 : 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step + 1) of \(pages.count)")

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    if step > 0 {
                        Button("Back") { step -= 1 }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                            .glassEffectID("back", in: namespace)
                    }
                    Button(action: advance) {
                        Text(primaryTitle)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(isRequesting)
                    .glassEffectID("primary", in: namespace)
                }
            }

            if step == pages.count - 1 {
                Button("Not now", action: onFinish)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }

    private var primaryTitle: String {
        step < pages.count - 1 ? L("Continue") : L("Allow microphone")
    }

    private func advance() {
        if step < pages.count - 1 {
            step += 1
            return
        }
        isRequesting = true
        Task {
            _ = await AVAudioApplication.requestRecordPermission()
            isRequesting = false
            onFinish()
        }
    }
}

#Preview {
    OnboardingView {}
}
