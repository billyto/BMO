import SwiftUI
import AppKit
import AVFoundation

@MainActor
class TranslationResultWindow: NSObject {
    private var window: NSWindow?
    private var autoCloseTimer: Timer?

    init(original: String, translated: String, detectedSource: Language? = nil) {
        super.init()
        setupWindow(original: original, translated: translated, detectedSource: detectedSource)
    }

    private func setupWindow(original: String, translated: String, detectedSource: Language?) {
        let contentView = TranslationResultView(
            original: original,
            translated: translated,
            detectedSource: detectedSource,
            onCopy: { [weak self] in
                self?.copyToClipboard(translated)
            },
            onClose: { [weak self] in
                self?.close()
            }
        )

        let hostingController = NSHostingController(rootView: contentView)
        let win = NSWindow(contentViewController: hostingController)
        window = win

        win.styleMask = [.borderless, .nonactivatingPanel]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.level = .floating
        win.hasShadow = true
        win.isMovableByWindowBackground = true

        // Size to fit the SwiftUI content rather than guessing a fixed height —
        // translation length varies a lot and the new card layout grows
        // vertically with it. Using sizeThatFits(in:) forces SwiftUI to
        // measure synchronously against the width constraint; the bare
        // `.view.fittingSize` returns ~zero before the controller's view has
        // been attached, which would collapse our positioning math and let
        // the later auto-resize push the window into the bottom-right corner.
        let fittingSize = hostingController.sizeThatFits(in: NSSize(
            width: SigSpacing.popoverWidth,
            height: .greatestFiniteMagnitude
        ))
        win.setContentSize(fittingSize)

        // Position near mouse cursor — pick the screen the cursor is actually on
        // (NSScreen.main is the screen with key window, not the cursor's screen)
        // and clamp all four edges within its visibleFrame (excludes menu bar / Dock).
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let screenFrame = screen?.visibleFrame {
            let windowSize = win.frame.size
            var windowOrigin = mouseLocation
            windowOrigin.x += 20
            windowOrigin.y -= 40

            if windowOrigin.x + windowSize.width > screenFrame.maxX {
                windowOrigin.x = screenFrame.maxX - windowSize.width - 10
            }
            if windowOrigin.x < screenFrame.minX {
                windowOrigin.x = screenFrame.minX + 10
            }
            // setFrameTopLeftPoint treats y as the window's top edge.
            if windowOrigin.y > screenFrame.maxY {
                windowOrigin.y = screenFrame.maxY - 10
            }
            if windowOrigin.y - windowSize.height < screenFrame.minY {
                windowOrigin.y = screenFrame.minY + windowSize.height + 10
            }
            // Re-clamp the top edge after the bottom adjustment. The
            // ScrollView in translationCard caps height at ~320pt + chrome so
            // the window should fit any reasonable screen, but on a tiny
            // display the bottom clamp could still push the top above maxY.
            // Better to clip the bottom than to render the close button
            // off-screen.
            if windowOrigin.y > screenFrame.maxY {
                windowOrigin.y = screenFrame.maxY
            }

            win.setFrameTopLeftPoint(windowOrigin)
        }

        let timeout = AppSettings.shared.effectiveTimeout
        if timeout > 0 {
            autoCloseTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.close()
                }
            }
        }
    }

    func show() {
        window?.orderFrontRegardless()
    }

    func close() {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
        window?.close()
        window = nil
    }

    private func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // No beep — the SwiftUI checkmark flash is the feedback now.
    }
}

// MARK: - View

struct TranslationResultView: View {
    let original: String
    let translated: String
    /// What DeepL's `detected_source_language` came back as. Drives the
    /// direction label and per-side TTS voice. Nil means DeepL returned a
    /// language code that doesn't fit our DA/EN `Language` enum — i.e.
    /// anything other than Danish or English (French, German, Spanish, etc.).
    /// In that case we hide the direction badge and default TTS to en-US.
    let detectedSource: Language?
    let onCopy: () -> Void
    let onClose: () -> Void

    @StateObject private var viewModel: TranslationResultViewModel
    // Observed so the bookmark reflects the card list live (e.g. the same
    // phrase already bookmarked from the popover).
    @ObservedObject private var settings = AppSettings.shared
    @State private var isCopied = false
    @State private var copyResetTask: Task<Void, Never>?

    /// `phoneticsService` defaults to the real espeak-ng-backed one for
    /// production (TranslationResultWindow.setupWindow); #Preview passes a
    /// mock so Xcode Canvas never shells out to a real subprocess.
    init(
        original: String,
        translated: String,
        detectedSource: Language?,
        onCopy: @escaping () -> Void,
        onClose: @escaping () -> Void,
        phoneticsService: PhoneticsService = PhoneticsService(),
        danishWordClassService: DanishWordClassService = DanishWordClassService()
    ) {
        self.original = original
        self.translated = translated
        self.detectedSource = detectedSource
        self.onCopy = onCopy
        self.onClose = onClose
        _viewModel = StateObject(wrappedValue: TranslationResultViewModel(
            phoneticsService: phoneticsService,
            danishWordClassService: danishWordClassService
        ))
    }

    private var sourceLanguage: Language? { detectedSource }
    private var targetLanguage: Language? {
        guard let detectedSource else { return nil }
        // autoTranslate's contract: when source is English we re-translate to
        // Danish; everything else lands in English.
        return detectedSource == .english ? .danish : .english
    }

    /// Nil when DeepL detected a non-DA/EN source — no Danish side to card.
    private var ankiCandidate: AnkiCard? {
        guard let source = sourceLanguage, let target = targetLanguage else { return nil }
        return AnkiCard(
            source: original,
            translated: translated,
            from: source,
            to: target,
            ipa: viewModel.danishIPA,
            danishWordClasses: viewModel.danishWordClasses
        )
    }

    /// English side's class, as in the popover; `original`/`translated` are
    /// fixed for the window's lifetime, so computing it on render is cheap.
    private var englishWordClass: WordClass? {
        guard settings.showWordClass, let source = sourceLanguage, let target = targetLanguage else { return nil }
        return WordClassTagger.wordClass(source: original, translated: translated, from: source, to: target)
    }

    /// Chip contents for the side in `language`: Danish from Wiktionary,
    /// English from the on-device tagger. Nil language (non-DA/EN source) → none.
    private func wordClasses(for language: Language?) -> [WordClass] {
        // Checked on every render, so turning the setting off hides a
        // Danish chip that has already loaded.
        guard settings.showWordClass else { return [] }
        switch language {
        case .danish: return viewModel.danishWordClasses
        case .english: return englishWordClass.map { [$0] } ?? []
        case nil: return []
        }
    }

    private var directionLabel: String? {
        guard let source = sourceLanguage, let target = targetLanguage else { return nil }
        return "\(Self.flag(for: source))  →  \(Self.flag(for: target))"
    }

    private static func flag(for language: Language) -> String {
        switch language {
        case .danish: return "🇩🇰"
        case .english: return "🇬🇧"
        }
    }

    private static func voiceCode(for language: Language?) -> String {
        switch language {
        case .danish: return "da-DK"
        case .english, nil: return "en-US"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !original.isEmpty {
                originalRow
            }
            translationCard
        }
        .padding(SigSpacing.panelPadding - 2)
        .frame(width: SigSpacing.popoverWidth)
        .background(SigTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: SigRadius.panel))
        .overlay(
            RoundedRectangle(cornerRadius: SigRadius.panel)
                .stroke(SigTheme.divider, lineWidth: 1)
        )
        .onDisappear {
            // Window may close before the 1.8s reset fires (auto-dismiss, the
            // X button, or a follow-up translation replacing us). Cancel so
            // the Task doesn't keep the @State alive and try to mutate after
            // teardown.
            copyResetTask?.cancel()
            copyResetTask = nil
        }
        .task {
            // Both lookups at once; .task cancels them if the window closes.
            async let ipa: Void = viewModel.fetchDanishIPAIfNeeded(
                original: original, translated: translated, detectedSource: detectedSource
            )
            async let classes: Void = viewModel.fetchDanishWordClassesIfNeeded(
                original: original, translated: translated, detectedSource: detectedSource
            )
            _ = await (ipa, classes)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Sig")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(SigTheme.accent)
            if let dir = directionLabel {
                Text(dir)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(SigTheme.textMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(SigTheme.chipBg))
            }
            Spacer()
            SigIconButton.compact(
                systemName: "xmark",
                tint: SigTheme.textMuted,
                help: "Close",
                action: onClose
            )
        }
    }

    private var originalRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 6) {
                Text(original)
                    .font(.system(size: 12.5))
                    .foregroundColor(SigTheme.textMuted)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .lineLimit(3)
                    .truncationMode(.tail)
                let isPlayingOriginal = viewModel.isSpeaking && viewModel.currentSpeakingText == original
                SigIconButton.compact(
                    systemName: isPlayingOriginal ? "speaker.wave.3.fill" : "speaker.wave.2",
                    tint: isPlayingOriginal ? SigTheme.accent : SigTheme.textMuted,
                    help: isPlayingOriginal ? "Stop" : "Speak original",
                    action: {
                        viewModel.speak(text: original, voiceCode: Self.voiceCode(for: sourceLanguage))
                    }
                )
            }
            if sourceLanguage == .danish, let ipa = viewModel.danishIPA {
                Text(ipa)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(SigTheme.textMuted)
            }
            if let sourceLanguage {
                WordClassChip(classes: wordClasses(for: sourceLanguage), language: sourceLanguage)
            }
        }
    }

    private var translationCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                // Cap the visible height so a very long translation can't make the
                // window taller than the screen (would otherwise leave the top
                // edge off-screen after the bottom clamp in setupWindow).
                ScrollView(.vertical) {
                    Text(translated)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(SigTheme.textPrimary)
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 320)
                VStack(spacing: 3) {
                    let isPlayingTranslation = viewModel.isSpeaking && viewModel.currentSpeakingText == translated
                    SigIconButton.compact(
                        systemName: isPlayingTranslation ? "speaker.wave.3.fill" : "speaker.wave.2",
                        tint: isPlayingTranslation ? SigTheme.accent : SigTheme.textMuted,
                        help: isPlayingTranslation ? "Stop" : "Speak translation",
                        action: {
                            viewModel.speak(text: translated, voiceCode: Self.voiceCode(for: targetLanguage))
                        }
                    )
                    SigIconButton.compact(
                        systemName: isCopied ? "checkmark" : "doc.on.doc",
                        tint: isCopied ? SigTheme.success : SigTheme.textMuted,
                        help: isCopied ? "Copied" : "Copy",
                        action: performCopy
                    )
                    if let card = ankiCandidate {
                        let state = settings.ankiCards.markState(forDanish: card.danish)
                        SigIconButton.compact(
                            systemName: state.systemName,
                            tint: state.tint,
                            help: state.help,
                            action: { settings.ankiCards.toggle(card) }
                        )
                    }
                }
            }
            if targetLanguage == .danish, let ipa = viewModel.danishIPA {
                Text(ipa)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(SigTheme.textMuted)
            }
            if let targetLanguage {
                WordClassChip(classes: wordClasses(for: targetLanguage), language: targetLanguage)
            }
        }
        .padding(12)
        .background(SigTheme.resultBg)
        .clipShape(RoundedRectangle(cornerRadius: SigRadius.input))
        .overlay(
            RoundedRectangle(cornerRadius: SigRadius.input)
                .stroke(SigTheme.resultBorder, lineWidth: 1.5)
        )
    }

    private func performCopy() {
        onCopy()
        isCopied = true
        // Cancel any in-flight reset so a quick second click doesn't have the
        // first task's 1.8s timer prematurely clear the second flash.
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            isCopied = false
        }
    }
}

// MARK: - View model

@MainActor
class TranslationResultViewModel: ObservableObject {
    @Published var isSpeaking: Bool = false
    @Published var currentSpeakingText: String = ""
    @Published var danishIPA: String?
    @Published var danishWordClasses: [WordClass] = []

    private let speechSynthesizer = AVSpeechSynthesizer()
    private var speechDelegate: TranslationSpeechDelegate?
    private let phoneticsService: PhoneticsService

    private let danishWordClassService: DanishWordClassService

    init(
        phoneticsService: PhoneticsService = PhoneticsService(),
        danishWordClassService: DanishWordClassService = DanishWordClassService()
    ) {
        self.phoneticsService = phoneticsService
        self.danishWordClassService = danishWordClassService
        speechDelegate = TranslationSpeechDelegate(viewModel: self)
        speechSynthesizer.delegate = speechDelegate
    }

    /// Called from `.task { }` in the view, so SwiftUI cancels it automatically
    /// if the window is torn down mid-lookup. `original`/`translated` are fixed
    /// for the window's lifetime — no further cancellation bookkeeping needed.
    func fetchDanishIPAIfNeeded(original: String, translated: String, detectedSource: Language?) async {
        guard AppSettings.shared.showIPA, let detectedSource else { return }
        // detectedSource/target here play the role of TranslatorViewModel's
        // sourceLanguage/targetLanguage — the reused helper just needs "from"
        // and "to" in that same sense.
        let target: Language = detectedSource == .english ? .danish : .english
        let danish = danishText(source: original, translated: translated, from: detectedSource, to: target)
        guard let danish, !danish.isEmpty else { return }

        let result = try? await phoneticsService.ipa(for: danish, language: .danish)
        guard !Task.isCancelled else { return }
        danishIPA = result
    }

    /// Wiktionary word classes for the Danish side. Same lifetime/cancellation
    /// story as `fetchDanishIPAIfNeeded`.
    func fetchDanishWordClassesIfNeeded(original: String, translated: String, detectedSource: Language?) async {
        guard AppSettings.shared.showWordClass, let detectedSource else { return }
        let target: Language = detectedSource == .english ? .danish : .english
        let danish = danishText(source: original, translated: translated, from: detectedSource, to: target)
        guard let danish, !danish.isEmpty else { return }

        let result = await danishWordClassService.wordClasses(for: danish)
        guard !Task.isCancelled else { return }
        danishWordClasses = result
    }

    /// Caller chooses the voice (the autoTranslate detection gives us the
    /// correct language per side; no need for the old "Danish indicator words"
    /// heuristic that misfired on short English text containing 'i' / 'a').
    func speak(text: String, voiceCode: String) {
        // Same-button tap = stop; different-button tap (other text) = stop the
        // current utterance and start the requested one. Without the text check,
        // clicking "Speak translation" while the original is playing would just
        // stop playback and the user would have to click a second time.
        if speechSynthesizer.isSpeaking {
            let wasSameText = (text == currentSpeakingText)
            speechSynthesizer.stopSpeaking(at: .immediate)
            isSpeaking = false
            currentSpeakingText = ""
            if wasSameText { return }
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voiceCode == "da-DK"
            ? AppSettings.shared.danishSpeechVoice
            : AVSpeechSynthesisVoice(language: voiceCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate

        currentSpeakingText = text
        isSpeaking = true
        speechSynthesizer.speak(utterance)
    }

    fileprivate func speechDidFinish() {
        isSpeaking = false
        currentSpeakingText = ""
    }
}

final class TranslationSpeechDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    weak var viewModel: TranslationResultViewModel?

    init(viewModel: TranslationResultViewModel) {
        self.viewModel = viewModel
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            viewModel?.speechDidFinish()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            viewModel?.speechDidFinish()
        }
    }
}

#Preview("DA → EN") {
    TranslationResultView(
        original: "Hej! Hvordan har du det?",
        translated: "Hello! How are you?",
        detectedSource: .danish,
        onCopy: {},
        onClose: {},
        phoneticsService: PhoneticsService(runner: MockPhoneticsRunner()),
        danishWordClassService: DanishWordClassService(lookup: MockDanishWordClassLookup())
    )
}

#Preview("EN → DA") {
    TranslationResultView(
        original: "Where is the train station?",
        translated: "Hvor er togstationen?",
        detectedSource: .english,
        onCopy: {},
        onClose: {},
        phoneticsService: PhoneticsService(runner: MockPhoneticsRunner()),
        danishWordClassService: DanishWordClassService(lookup: MockDanishWordClassLookup())
    )
}
