import SwiftUI
import TaggerCore

/// Banner on top of the library: says what is going on and offers the one next step (add, tag, stop, save).
struct HeroCard: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryModel.self) private var library
    let addFiles: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(headline)
                .font(.rubik(26, .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            detail
                .frame(minHeight: 36, alignment: .topLeading)
            HStack(spacing: 10) { actions }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .padding(.trailing, 150)
        .frame(maxWidth: .infinity, minHeight: 164, alignment: .leading)
        .foregroundStyle(.white)
        .background { HeroArtwork() }
        .clipShape(.rect(cornerRadius: 24))
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Text

    private var headline: String {
        if library.isAdding { return "Dateien werden eingelesen …" }
        if library.isSaving { return "Wird geschrieben und geprüft …" }
        if library.isRunning { return library.runKind == .tag ? "Tracks werden gesucht …" : "Cover werden gesucht …" }
        if library.rows.isEmpty { return "Bring Ordnung in deine Tracks" }
        let pending = library.pendingCount
        if pending > 0 { return pending == 1 ? "1 Track wartet auf dich" : "\(pending) Tracks warten auf dich" }
        if library.writeSummary != nil { return "Fertig" }
        let count = library.rows.count
        return count == 1 ? "1 Track in der Liste" : "\(count) Tracks in der Liste"
    }

    @ViewBuilder
    private var detail: some View {
        if library.isRunning {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(library.counts.done), total: Double(max(library.runTotal, 1)))
                    .tint(.white)
                    .frame(maxWidth: 340)
                    .accessibilityLabel("Fortschritt")
                caption(runSummary)
            }
        } else if library.isSaving || library.isAdding {
            ProgressView().controlSize(.small)
        } else if library.showsProgress, let summary = library.writeSummary {
            let isOK = summary.verifyFailed + summary.failed == 0
            Label {
                caption(summary.text)
            } icon: {
                Image(systemName: isOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isOK ? .green : .orange)
            }
        } else if let blocker {
            caption(blocker)
        } else if library.rows.isEmpty {
            caption("MP3, FLAC, AIFF, WAV, M4A und OGG. Ordner werden mit allen Unterordnern eingelesen.")
        } else if library.showsProgress, library.runTotal > 0 {
            caption(runSummary)
        } else if library.pendingCount > 0 {
            caption("Prüfe die Vorschläge. Erst „Speichern“ schreibt in deine Dateien.")
        } else {
            caption("„Taggen“ sammelt nur Vorschläge, noch wird nichts in deine Dateien geschrieben.")
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.rubik(13).monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Why "Taggen" is not available although there are files.
    private var blocker: String? {
        guard !library.rows.isEmpty, library.pendingCount == 0 else { return nil }
        if settings.activePlatforms.isEmpty { return "Keine Plattform ist aktiv. Schalte links unter „Plattformen“ eine ein." }
        if settings.options.fields.isEmpty { return "Kein Feld ist ausgewählt. Wähle links unter „Optionen“ Felder aus." }
        return nil
    }

    private var runSummary: String {
        let c = library.counts
        var parts = ["\(c.done) / \(library.runTotal)"]
        switch library.runKind {
        case .tag:
            parts += ["\(c.found) gefunden", "\(c.notFound) nicht gefunden"]
        case .cover:
            parts += ["\(c.found) Cover gefunden", "\(c.notFound + c.failed) ohne Cover"]
        }
        if library.runKind == .tag, c.failed > 0 { parts.append("\(c.failed) Fehler") }
        if !library.isRunning && c.done < library.runTotal { parts.append("gestoppt") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Actions

    @ViewBuilder
    private var actions: some View {
        if library.isRunning {
            Button("Stopp", systemImage: "stop.fill") { library.stop() }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Lauf anhalten; laufende Dateien bleiben unverändert")
        } else if library.rows.isEmpty {
            Button("Dateien hinzufügen", systemImage: "plus", action: addFiles)
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(library.isBusy)
        } else {
            let pending = library.pendingCount
            if pending > 0 {
                Button("Speichern (\(pending))", systemImage: "square.and.arrow.down") {
                    library.save(onlySelection: false)
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(library.isBusy)
                .help("Alle offenen Änderungen in die Dateien schreiben (⌘S)")
            }
            tagButton(prominent: pending == 0)
        }
        if library.canUndo, !library.isRunning {
            Button("Rückgängig", systemImage: "arrow.uturn.backward") { library.undo() }
                .buttonStyle(PillButtonStyle())
                .disabled(library.isBusy)
                .help("Letztes Speichern rückgängig machen (⌥⌘Z)")
        }
    }

    private func tagButton(prominent: Bool) -> some View {
        let count = library.tagTargets.count
        let title = library.selection.isEmpty ? "Taggen (\(count))" : "Auswahl taggen (\(count))"
        return Button(title, systemImage: "sparkles") { library.start(settings: settings) }
            .buttonStyle(PillButtonStyle(prominent: prominent))
            .disabled(!library.canTag(settings) || count == 0)
            .help(count == 0 ? "Alle Dateien haben offene Änderungen"
                  : "Vorschläge von den Plattformen holen, noch nicht speichern")
    }
}

extension LibraryModel {
    /// Whether a run can start at all: nothing else is going on, and a platform and a field are active.
    func canTag(_ settings: AppSettings) -> Bool {
        !isBusy && !settings.activePlatforms.isEmpty && !settings.options.fields.isEmpty
    }
}

/// Decorative background of the hero: gradient, a few stars, the logo large at the right edge.
private struct HeroArtwork: View {
    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
        (0.46, 0.20, 1.2), (0.52, 0.72, 1.8), (0.58, 0.36, 1.0), (0.63, 0.86, 1.3), (0.67, 0.14, 1.8),
        (0.71, 0.55, 1.1), (0.94, 0.12, 1.4), (0.97, 0.64, 1.9), (0.90, 0.92, 1.2), (0.40, 0.90, 1.1),
    ]

    var body: some View {
        BrandGradient()
            .overlay {
                Canvas { context, size in
                    for star in Self.stars {
                        let rect = CGRect(x: star.x * size.width - star.r, y: star.y * size.height - star.r,
                                          width: star.r * 2, height: star.r * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.7)))
                    }
                }
            }
            .overlay(alignment: .trailing) {
                LogoMark(color: .white.opacity(0.92))
                    .frame(width: 128, height: 128)
                    .shadow(color: Theme.magenta.opacity(0.9), radius: 30)
                    .padding(.trailing, 28)
            }
            .accessibilityHidden(true)
    }
}
