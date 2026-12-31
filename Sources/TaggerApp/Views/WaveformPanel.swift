import SwiftUI
import TaggerCore

/// Waveform of one track with its cue points and the elapsed and total time. Click or drag to move the
/// playhead; the chips below jump to a cue and play from there.
struct WaveformPanel: View {
    @Environment(PlayerModel.self) private var player
    @Environment(CueLibrary.self) private var cueLibrary
    let url: URL
    @ViewState private var waveform: Waveform?
    @ViewState private var isLoaded = false
    @ViewState private var cues: [CuePoint] = []

    var body: some View {
        VStack(spacing: 8) {
            if player.failed == url || (isLoaded && waveform == nil) {
                Label("Diese Datei lässt sich nicht abspielen.", systemImage: "speaker.slash")
                    .font(.rubik(12))
                    .foregroundStyle(Theme.mist)
            } else if let waveform, waveform.duration > 0 {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.isPlaying(url))) { _ in
                    WaveformStrip(waveform: waveform, cues: cues, time: player.time(of: url)) { player.seek(url, to: $0) }
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(height: WaveformStrip.height + 22)
                    .accessibilityLabel("Wellenform wird berechnet")
            }
            if !cues.isEmpty { cueChips }
        }
        .task(id: cueLibrary.state) { cues = await cueLibrary.cues(for: url) }
        .task(id: url) {
            waveform = await player.waveform(for: url)
            if !Task.isCancelled { isLoaded = true }
        }
    }

    private var cueChips: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
            ForEach(Array(cues.enumerated()), id: \.offset) { _, cue in
                Button { player.play(url, from: cue.start) } label: {
                    HStack(spacing: 6) {
                        Text(cue.badge)
                            .font(.rubik(10, .semibold))
                            .foregroundStyle(cue.badgeText)
                            .frame(minWidth: 17, minHeight: 17)
                            .background(cue.tint, in: .rect(cornerRadius: 5))
                        Text(cue.title).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(Self.clock(cue.start))
                            .monospacedDigit()
                            .foregroundStyle(Theme.mist)
                    }
                    .font(.rubik(11))
                    .padding(.horizontal, 7)
                    .frame(height: 27)
                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 9))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Ab „\(cue.title)“ abspielen")
            }
        }
    }

    static func clock(_ time: TimeInterval) -> String {
        let seconds = max(0, Int(time))
        return "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
    }
}

private struct WaveformStrip: View {
    static let height: CGFloat = 46
    let waveform: Waveform
    let cues: [CuePoint]
    let time: TimeInterval
    let seek: (TimeInterval) -> Void

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                Canvas { context, size in draw(in: context, size: size) }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        let share = min(max(0, value.location.x / max(1, geometry.size.width)), 1)
                        seek(share * waveform.duration)
                    })
            }
            .frame(height: Self.height)
            HStack {
                Text(WaveformPanel.clock(time))
                Spacer()
                Text(WaveformPanel.clock(waveform.duration))
            }
            .font(.rubik(11).monospacedDigit())
            .foregroundStyle(Theme.mist)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(WaveformPanel.clock(time)) von \(WaveformPanel.clock(waveform.duration))")
        .accessibilityAdjustableAction { direction in
            seek(time + (direction == .increment ? 10 : -10))
        }
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let top: CGFloat = 8 // room for the cue flags
        let area = size.height - top
        func x(_ t: TimeInterval) -> CGFloat { size.width * min(max(0, t / waveform.duration), 1) }

        for cue in cues {
            guard let end = cue.end else { continue }
            let loop = CGRect(x: x(cue.start), y: top, width: max(1, x(end) - x(cue.start)), height: area)
            context.fill(Path(loop), with: .color(cue.tint.opacity(0.3)))
        }
        let step = size.width / CGFloat(max(1, waveform.peaks.count))
        let head = x(time)
        for (i, peak) in waveform.peaks.enumerated() {
            let height = max(2, CGFloat(peak) * area)
            let left = CGFloat(i) * step
            let bar = CGRect(x: left, y: top + (area - height) / 2, width: max(1, step * 0.6), height: height)
            context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(.white.opacity(left < head ? 1 : 0.38)))
        }
        for cue in cues {
            let left = min(x(cue.start), size.width - 2)
            context.fill(Path(CGRect(x: left, y: 0, width: 2, height: size.height)), with: .color(cue.tint))
            context.fill(Path(CGRect(x: left, y: 0, width: 7, height: 6)), with: .color(cue.tint))
        }
        context.fill(Path(CGRect(x: min(head, size.width - 1.5), y: 0, width: 1.5, height: size.height)),
                     with: .color(.white))
    }
}

extension CuePoint {
    /// Pad number, "L" for a loop without a pad, "M" for a memory cue.
    var badge: String { pad.map(String.init) ?? (end == nil ? "M" : "L") }
    var title: String { name.isEmpty ? (end == nil ? "Cue" : "Loop") : name }

    var tint: SwiftUI.Color {
        guard let rgb = displayColor else { return end == nil ? .orange : .green }
        return SwiftUI.Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// Black or white, whichever reads better on `tint`.
    var badgeText: SwiftUI.Color {
        guard let rgb = displayColor else { return .black }
        return Self.lightness(rgb) > 0.55 ? .black : .white
    }

    /// The cue's colour, mixed with white when it is too dark to stand out on the dark card.
    private var displayColor: (red: Double, green: Double, blue: Double)? {
        guard let color else { return nil }
        let rgb = (red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255)
        let lightness = Self.lightness(rgb)
        guard lightness < 0.4 else { return rgb }
        let white = (0.4 - lightness) / (1 - lightness)
        return (red: rgb.red + (1 - rgb.red) * white, green: rgb.green + (1 - rgb.green) * white,
                blue: rgb.blue + (1 - rgb.blue) * white)
    }

    private static func lightness(_ rgb: (red: Double, green: Double, blue: Double)) -> Double {
        0.299 * rgb.red + 0.587 * rgb.green + 0.114 * rgb.blue
    }
}
