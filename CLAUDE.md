# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

BMO (branded as "Sig") is a macOS menu bar application for Danish ↔ English translation using the DeepL API. It's a Swift Package Manager project targeting macOS 14+ with SwiftUI.

## Essential Commands

### Building and Running

```bash
# Build release binary
swift build -c release

# Build the macOS app bundle (creates Sig.app)
./build-app.sh

# One-time install: LaunchAgent that auto-exports DEEPL_API_KEY to launchctl at every login
./install-launchagent.sh

# Manual fallback: re-export DEEPL_API_KEY for the current session (must be re-run after each restart)
./setup-env.sh

# Run from command line (requires DEEPL_API_KEY in environment)
.build/release/BMO

# Open in Xcode
open Package.swift
```

### Testing

```bash
# Run unit tests only
swift test

# Run with integration tests (requires API key)
DEEPL_API_KEY=your-key ENABLE_INTEGRATION_TESTS=1 swift test
```

### Xcode Development

To run in Xcode, you must set the `DEEPL_API_KEY` environment variable:
1. Edit Scheme → Run → Arguments tab → Environment Variables
2. Add: `DEEPL_API_KEY` = `your-api-key-here`

## Architecture

### Target Structure

The project uses a library + executable pattern to support SwiftUI previews:

- **BMOLib** (library target): Contains all SwiftUI views, business logic, and supports Xcode previews
- **BMO** (executable target): Minimal entry point that depends on BMOLib
  - `main.swift` picks the `App` struct at runtime: `BMOApp` (macOS 15+) marks its placeholder `Settings { EmptyView() }` scene `.defaultLaunchBehavior(.suppressed)`; otherwise SwiftUI opens it as an empty "Sig Settings" window at launch (#18). `SceneBuilder` can't do `if #available`, hence two structs (`BMOAppMacOS14` for macOS 14)

This separation is critical because SPM executable targets don't support SwiftUI previews, but library targets do.

### Key Components

**AppDelegate** (Sources/BMOLib/AppDelegate.swift:4)
- Creates and manages the NSStatusItem (menu bar icon)
- Initializes the NSPopover containing the SwiftUI view
- Validates DEEPL_API_KEY on launch
- Loads custom menu bar icon from Resources/

**TranslatorView + TranslatorViewModel** (Sources/BMOLib/TranslatorView.swift:4-202)
- Main SwiftUI interface using MVVM pattern
- ViewModel is @MainActor and handles async translation calls
- Includes AVFoundation integration for Danish text-to-speech
- Contains mock NetworkClient for Xcode previews

**TranslationService** (Sources/BMOLib/TranslationService.swift:44)
- Core translation logic, marked as Sendable for Swift 6 concurrency
- Dependency injection via NetworkClient protocol for testability
- Throws strongly-typed TranslationError enum

**NetworkClient Protocol** (Sources/BMOLib/TranslationService.swift:38)
- Abstraction for HTTP calls to DeepL API
- URLSessionNetworkClient is the production implementation
- MockNetworkClient used in tests and previews

### Configuration

**APIConfiguration** (Sources/BMOLib/Configuration.swift:5)
- Centralizes DeepL API endpoint configuration
- Defaults to free tier endpoint: api-free.deepl.com
- Supports custom configuration for testing

### Environment Variables

The app requires `DEEPL_API_KEY` to function:
- Command line: Set in `~/.zshenv` (not `~/.zshrc` — `.zshenv` is loaded for non-interactive shells too, which is what `launchctl` and the LaunchAgent read)
- Xcode: Set in scheme environment variables
- GUI apps: Run `./install-launchagent.sh` once to install `com.bmo.envsetup.plist`, which re-exports `DEEPL_API_KEY` to `launchctl` at every login. `./setup-env.sh` is the manual fallback (must be re-run after each restart)

### Menu Bar Icon

Custom icon loading logic (Sources/BMOLib/AppDelegate.swift:66):
- Attempts to load from Resources/menubar-icon.pdf or .png
- Sets `isTemplate = true` for automatic dark/light mode adaptation
- Falls back to SF Symbol "service.dog" if custom icon not found

## Testing Strategy

**Unit Tests** (Tests/BMOTests/TranslationServiceTests.swift)
- Use MockNetworkClient to avoid hitting real API
- Test error handling, validation, and business logic

**Integration Tests** (Tests/BMOTests/TranslationServiceIntegrationTests.swift)
- Only run when ENABLE_INTEGRATION_TESTS=1 is set
- Hit real DeepL API, require valid DEEPL_API_KEY
- Validate actual translation quality

## SwiftUI Previews

All SwiftUI views in BMOLib support live previews in Xcode:
1. Open TranslatorView.swift in Xcode
2. Enable Canvas: ⌥⌘↩ or Editor → Canvas
3. Previews use MockNetworkClient, no API key needed
4. See preview definitions at Sources/BMOLib/TranslatorView.swift:344

## App Bundle Structure

The `build-app.sh` script creates a proper macOS app bundle:
- Binary copied to Sig.app/Contents/MacOS/Sig
- Info.plist defines bundle metadata
- AppIcon.icns provides app icon
- Resources folder bundled automatically

## Language Support

Currently supports only Danish ↔ English via Language enum (Sources/BMOLib/TranslationService.swift:5). To add new language pairs:
1. Add cases to Language enum
2. Update UI in TranslatorView
3. Consider updating speech synthesis logic (only Danish TTS currently implemented)

## macOS Services Integration (v1.5)

The app now includes a system-wide translation service that appears in the macOS Services menu.

**ServiceProvider** (Sources/BMOLib/ServiceProvider.swift:5)
- Marked as @MainActor for Swift 6 concurrency safety
- Registered via `NSApp.servicesProvider` in AppDelegate
- Handles `translateText` method called by macOS Services infrastructure
- Auto-detects language by trying both directions (DA→EN, then EN→DA if first fails)
- Limits text to 5000 characters to prevent API abuse

**TranslationResultWindow** (Sources/BMOLib/TranslationResultWindow.swift:5)
- SwiftUI-based floating window for displaying translation results
- Positioned near mouse cursor when service is invoked
- Auto-dismisses after `AppSettings.shared.effectiveTimeout` (default 15s, user-configurable in Settings; 0 disables auto-dismiss)
- Includes copy-to-clipboard functionality
- Uses borderless window with floating level for non-intrusive display

**Info.plist Configuration**
- NSServices array declares the "Translate with BMO" service
- NSMessage: `translateText` maps to ServiceProvider method
- NSSendTypes: accepts `public.utf8-plain-text` and `NSStringPboardType`
- Service appears in right-click context menus when text is selected

**Service Registration**
- macOS automatically discovers services from Info.plist in app bundles
- Service cache can be refreshed with `/System/Library/CoreServices/pbs -flush`
- Users can enable/disable in System Settings → Keyboard → Services
- App must be in /Applications or ~/Applications for service to be discovered

## Popover Pin (v1.7)

The menu bar popover normally uses `NSPopover.behavior = .transient`, which auto-closes when it loses focus or the user clicks outside — disruptive during a long translation session (e.g. tabbing to another app to reference text). A footer pin toggle lets the user keep it open on demand.

**TranslatorViewModel.isPinned** (Sources/BMOLib/TranslatorView.swift)
- `@Published`, session-only — not persisted to `AppSettings`/`UserDefaults`
- Toggled via the pin footer button (next to Settings) in `FooterRow`

**AppDelegate**
- Constructs `translatorViewModel` itself (rather than letting `TranslatorView` own it internally) so it can subscribe to `$isPinned` via Combine and flip `popover.behavior` between `.transient` (default) and `.applicationDefined` (pinned — disables NSPopover's automatic dismissal entirely)
- `TranslatorView` takes this injected view model via `@ObservedObject`, not `@StateObject`, since AppDelegate — not the view — owns its lifecycle
- `togglePopover()`'s manual-close path always resets `isPinned = false` before calling `performClose`, so every fresh open starts unpinned and auto-dismissing again

## Danish IPA Pronunciation (v1.9)

Optional IPA transcription (e.g. `/hɛjˀ/`) shown alongside whichever side of a translation is Danish — the input when translating DA→EN, the output when translating EN→DA. Computed once per completed translation, not live-as-you-type.

**Data source: espeak-ng** (Sources/BMOLib/PhoneticsService.swift)
- GPL-3.0, invoked as an external process via `Process` (not bundled/linked) — same relationship as the app has with any other CLI tool, so the app's own MIT license is unaffected
- Requires `brew install espeak-ng`; not bundled, not installed automatically
- `EspeakNG.executablePath()` checks well-known Homebrew/system install locations directly rather than relying on `Process`'s PATH lookup — same reasoning as `DEEPL_API_KEY`'s `.zshenv` requirement: launchd's PATH for GUI-launched apps is minimal
- `ProcessPhoneticsRunner` shells out to `espeak-ng -v da --ipa -q <text>`; arguments are passed as a `Process` array, not a shell string, so there's no injection concern
- `PhoneticsService` wraps it behind the `PhoneticsRunner` protocol — same DI shape as `TranslationService`/`NetworkClient` — for test/preview mocking

**EspeakAvailability** (Sources/BMOLib/EspeakAvailability.swift)
- `@MainActor` `ObservableObject`, mirrors `APIKeyMonitor`'s role — drives the Settings status row (not found / detected)

**Settings** — `AppSettings.showIPA`, default off (extra subprocess call per translation, and the dependency isn't installed by default)

**Display**
- Popover: `TranslatorViewModel.danishIPA`, recomputed in `refreshDanishIPA(source:translated:from:to:)` after a successful translation, on `swapLanguages()`, and on `restore(from:)` (not persisted in `HistoryItem` — recomputed on demand rather than migrating its schema)
- Services/hotkey floating window: `TranslationResultViewModel.fetchDanishIPAIfNeeded(original:translated:detectedSource:)`, called once via `.task { }` on `TranslationResultView` so SwiftUI cancels it automatically if the window closes mid-lookup

## Danish Voice

Which voice reads Danish aloud (popover, History rows, floating window). Issue #33.

**DanishVoice** (Sources/BMOLib/DanishVoice.swift) — same rule as Danki's `DanishVoice`: the best installed Danish voice (premium, then enhanced, then standard; ties by identifier), unless the user picked one. `AVSpeechSynthesisVoice(language: "da-DK")` alone gives the robotic compact Sara even when Sara/Magnus (Enhanced) are installed, so every Danish utterance goes through `AppSettings.danishSpeechVoice`
- `AppSettings.danishVoiceIdentifier`: nil = Automatic. A picked voice that's been removed since falls back to Automatic (`resolve(preferred:from:)`)
- Settings → Pronunciation → `DanishVoiceRow`: picker (Automatic + `choices(from:)`, which drops the duplicate compact/super-compact Sara), a sample button, and a hint pointing to System Settings → Accessibility → Spoken Content → Manage Voices when only standard voices are installed
- English playback is unchanged (`en-US` default voice)

## Anki Export (v1.10)

Bookmark translations from any surface, then export the pending ones as an Anki text-import file. Spec: `requirements/req_1_10.md`. AnkiConnect (direct push) is deliberately deferred.

**AnkiCard / AnkiCardList** (Sources/BMOLib/AnkiCard.swift)
- Always Danish-front / English-back regardless of translation direction — built via the shared `danishText(...)` helper; Danish is first because Anki dedups on the first field
- `AnkiCard.key(for:)` (trimmed + lowercased Danish) is the duplicate key: one card per Danish phrase across all surfaces
- `AnkiCardList` is a plain value type holding the mark/export rules so they're testable without the `AppSettings` singleton. `toggle` adds, or removes a *pending* match; it's a no-op on an *exported* match (re-adding would mint a new GUID → duplicate note in Anki). `markPending(id:)` is the "Export again" path: it clears `exportedAt` but keeps the id, so the re-import updates the existing note
- `card.id` doubles as the Anki note GUID in the export file, so re-imports update instead of duplicating

**AppSettings**
- `ankiCards` — stored separately from `translationHistory` (History is off by default and capped at 20), persisted as the plain `[AnkiCard]` array under `"ankiCards"`
- `ankiDeckName` (default `AnkiExporter.defaultDeckName` = `Dansk::fraSig`), `ankiIncludeIPA` (default on), and `ankiFileFormat` (`AnkiFileFormat` `.txt`/`.tsv`, default `.txt` — Anki imports both identically)

**AnkiExporter + AnkiExportModel** (Sources/BMOLib/AnkiExporter.swift)
- `AnkiExporter.makeFile(cards:deck:includeIPA:)` is pure: Anki 2.1.55+ headers (`#separator:tab`, `#html:true`, `#notetype:Basic`, `#deck:`, `#tags column:3`, `#guid column:4`), fields HTML-escaped (incl. `"` and `#`, which Anki's parser treats as quote/comment markers), newlines → `<br>`, tabs → spaces
- `AnkiExportModel.exportPending()` fills missing IPA via `PhoneticsService`, writes `~/Downloads/Sig-Anki-<yyyy-MM-dd-HHmm>.txt` (or `.tsv`) (suffixed `-2`, `-3`… if taken), reveals it in Finder, and only then marks the cards exported
- No `NSSavePanel` — it would take focus and close the `.transient` popover mid-export

**UI**
- Bookmark button (`bookmark` / `bookmark.fill`, styling shared via the `AnkiCardList.MarkState` extension in AnkiListView.swift): popover `FilledResult` (⌘D), floating `TranslationResultView` (hidden when `detectedSource == nil`), and `HistoryRow` (kept visible on marked rows)
- `TranslatorViewModel.translationSource` tracks the text the on-screen translation came from, since `inputText` can be edited after a translation lands; `ankiCandidate` pairs it with `translatedText`. `swapLanguages()` swaps that pair (not the edited, 500-char-truncated input) so a bookmark after a swap is still the real, full pair
- `ActiveView.anki` → `AnkiListView`, opened from the footer's `rectangle.stack` button (badge = pending count). Its `AnkiExportModel` is owned by `TranslatorViewModel.ankiExporter` and injected, so an in-progress export (and its `isExporting` guard) survives navigating Back; it shares the view model's `phoneticsService`, so #Preview stays on the mock
- Settings → Anki section: deck name, include-IPA toggle (with the espeak-ng status row)

## Word-Class Hint

A small chip ("verb", "noun", "adjective"…) on each side of a short translation, so a learner sees what kind of word they got. The two sides can disagree (gerne → "would like to", tillykke → "congratulations"), so each is labelled from its own source.

**WordClassTagger** (Sources/BMOLib/WordClass.swift)
- Apple's on-device `NLTagger` `.lexicalClass` scheme: free, offline, instant, no dependency
- NLTagger has no lexical-class model for Danish (every Danish word is `OtherWord`), so it always tags the **English** side of the pair; a word normally keeps its class across the translation
- Only inputs of up to `maxWords` (3) words; determiners/particles are ignored so "to run" → verb and "the house" → noun; words that disagree ("big house") or sentences give no hint
- No sentence context for a lone word, so ambiguous words get NLTagger's default reading ("run" → verb)

**DanishWordClassService** (same file) — Danish side
- English Wiktionary's REST endpoint `page/definition/<word>`, reading the `"da"` entries' `partOfSpeech`; behind the `DanishWordClassLookup` protocol (`MockDanishWordClassLookup` for #Preview, stubs in tests)
- Lists every class the word *can* be (tør → adjective · verb): no sentence context. Single words only, plus "at X" (narrowed to verb) and "en/et X" (narrowed to noun)
- Sends only that one Danish word, with a generic User-Agent and a 4s timeout. Session-only cache of successful answers; only HTTP 404 counts as "no entry" — any other failure (offline, timeout, 429, 5xx) throws, isn't cached, and the word is retried
- `lookup(_:)` returns `LookupResult` (`.found`/`.notFound`/`.notApplicable`/`.failed`); `wordClasses(for:)` flattens it for the UI, where a missing chip is the only outcome. Wiktionary being down shows no alert in the popover — the Danish chip just doesn't appear
- Export: `AnkiExportModel.fillDanishWordClasses(in:save:)` stops calling Wiktionary after the first `.failed` (so an outage costs one timeout, not one per card) and returns how many cards missed out; `notice` then shows an info line in `AnkiListView` ("…got the English word type instead…"). The export itself still succeeds and marks those cards exported too, so the notice points to "Export again" to retry them

**Wiring**
- `AppSettings.showWordClass`, default off (Settings → Grammar), gates both sides
- `TranslatorViewModel.englishWordClass` is computed, not stored: it follows translate/swap/restore/clear and the toggle with no bookkeeping. `danishWordClasses` is fetched async alongside the IPA (`refreshDanishWordClasses`, triggered from `refreshDanishIPA`) and reset in `clear()`/`performTranslation()`
- `wordClasses(for: Language)` picks the chip for a side and re-checks the setting on every read (so turning it off hides an already-loaded Danish chip); `inputWordClasses` hides the input chip once the input is edited away from `translationSource`. `WordClassChip` sits in `InputToolbar` (source side) and on the left of `FilledResult`'s icon row (result side). The floating window does the same per row, fetching Danish via `fetchDanishWordClassesIfNeeded` in its `.task`
- Anki: `AnkiCard.danishWordClasses` (optional, so older cards still decode; nil = not looked up yet, only non-empty answers stored) is saved at mark time when the surface already has it. With the setting on, `AnkiExportModel.exportPending()` looks up only cards without it (sequentially, sharing the popover's `DanishWordClassService` cache) and saves answers back via `AnkiCardList.setDanishWordClasses`, so each card hits Wiktionary at most once. `AnkiExporter.tags(for:includeWordClass:)` emits them as tags (`fraSig adjective verb`), falling back to the English side's class when there are none (phrase, no entry, failed lookup)

## Danki Export

A JSON snapshot of the bookmarked cards for the Danki iPhone app (repo `~/Developer/Danki`). **The format is a contract owned by Danki**: `schema/danki-export.schema.json`, `docs/card-format.md` and its `DankiCore` package. Change it there first, and bump `DankiExporter.schemaVersion` only together with Danki.

**DankiExporter** (Sources/BMOLib/DankiExporter.swift)
- `makeFile(cards:deck:appVersion:exportedAt:)` is pure and returns an `Encodable` `File` that mirrors DankiCore's types; `encode(_:)` uses the same encoder settings as `DankiExportCoder.encode` (ISO 8601, sorted keys)
- Full snapshot: *every* card in `ankiCards`, pending or exported, in one fixed file (`Sig-Danki.json`) that's overwritten each time. It never touches `exportedAt`, which tracks Anki only
- `card.id` = the Anki note GUID = Danki's card id, so the same card is linked across both apps
- One deck, from `ankiDeckName`. Sig stores no deck id, so `deckID(for:)` is a UUIDv5 of the name under a fixed namespace (never change it). Renaming the deck gives Danki a new deck
- `wordClasses` comes from `AnkiExporter.wordClasses(for:)`, the same rule as the Anki tags (saved Danish classes, else the English tagger's class)
- `updatedAt` = `AnkiCard.lastModified`: `AnkiCard.updatedAt` (optional, so older cards still decode) is bumped by `AnkiCardList.setIPA`/`setDanishWordClasses` when export fills in a detail, else `createdAt`. `exportForDanki()` re-reads the saved list after filling in, so the file gets those timestamps (and drops cards removed meanwhile)
- `gender` and `forms` come from `AnkiCard.danishInflection` (optional, nil until found). See **Danish Gender and Forms** below
- `example` comes from `AnkiCard.danishExample` (optional). See **Danish Example Sentences** below
- `deleted` is always false: removed cards aren't kept as tombstones. The contract (`docs/card-format.md` → "Snapshots, updates and deletes") says a file is a full snapshot, so Danki treats a card missing from it as deleted. Deck membership (`deckId`) always follows the file; `updatedAt` only decides card content, so a deck rename (new `deckId`, same `updatedAt`) still moves the cards
- Empty snapshot: with no cards, `exportForDanki()` still runs when `DankiExporter.previousExportExists()` finds an earlier `Sig-Danki.json` where the export would go, so removing the last card reaches Danki. `AnkiExportModel.hasDankiFile` (refreshed on the list's `onAppear` and after each Danki export, not per redraw) keeps the button on, labelled "Clear Sig's cards from Danki"
- `exportDirectory()`: `~/Library/Mobile Documents/com~apple~CloudDocs/Danki` when iCloud Drive is signed in (`FileManager.ubiquityIdentityToken`, no entitlement needed) *and* that folder exists (Sig isn't sandboxed), else Downloads. The folder alone isn't enough: it outlives signing out, and a file there would never sync

**Flow**: `AnkiExportModel.exportForDanki()` shares `isExporting`, `errorMessage`/`notice` and `fillMissingDetails(in:settings:)` (IPA + Danish word classes, saved back to the cards) with `exportPending()`. Triggered by `DankiExportButton` under the Anki export button in `AnkiListView`.

## Danish Gender and Forms (Danki)

Noun gender (`en`/`et`) and inflected forms on Danki cards, so "hund" is learnt as en hund, hunden, hunde, hundene. Issue #28. Danki export only: the Anki TSV is unchanged.

**Data** — `Sources/BMOLib/Resources/danish-forms.json` (~2.4 MB, ~35k single words), built by `scripts/build-danish-forms.py` from Kaikki.org's extract of English Wiktionary (CC BY-SA 4.0; credited in the README and in the file's `_source`). Shipped in the app: offline, nothing sent per card. To refresh, re-run the script (it downloads the extract, or takes a local `.jsonl.gz`) and commit the JSON
- Only keys Danki's `docs/card-format.md` names: nouns `gender`, `definite`, `plural`, `definitePlural`; verbs `present`, `past`, `perfect`; adjectives `neuter`, `plural`. New keys (e.g. `imperative`) need Danki's contract changed first
- A verb gets `perfect` only when Wiktionary gives the auxiliary (`har`/`er`); a bare participle is dropped rather than guessing `har` (wrong for `er` verbs). So most verbs have present and past only
- Parser leftovers are dropped: forms under 3 letters (gender markers like `c` filed as a definite), and noun forms that don't start like the word (vowel change allowed: and → ænder), which catches compounds whose entry inflects only the last part (elcykel → cykler)
- Two entries of the same class for a word: the first wins

**DanishForms** (Sources/BMOLib/DanishForms.swift)
- `inflection(for:classes:)` follows the issue's rules: single words plus "at X"/"en X"/"et X" (via `DanishWordClassService.query`); only the card's own word classes (`AnkiExporter.wordClasses(for:)`: saved Danish classes, else the English tagger's); a typed article gives the gender and wins over the table (tokens split by `DanishWordClassService.words(in:)`, so «en hus» counts); first class wins a shared key (`plural`)
- `DanishForms.bundled` decodes the table on first use

**Flow** — `exportForDanki()`, after `fillMissingDetails` (so word classes are in), runs `AnkiExportModel.danishInflections(for:)` in a detached task (the first call decodes the table) over every card, then applies the results with `AnkiCardList.setDanishInflection` to a copy of the list and saves it once (each `ankiCards` change re-encodes the whole list). `setDanishInflection` *replaces* the saved value and bumps `updatedAt` only when it differs: the table is the only source, so a card's forms follow its current word classes (e.g. verb forms from the English fallback are dropped once Wiktionary says noun) and a refreshed table

## Danish Example Sentences (Danki)

One Danish sentence with its English translation per Danki card, written to the card format's `example` (`danish`, `translation`). Issue #27. Danki export only: the Anki TSV is unchanged. Editing examples in Sig is a later issue.

**Data** — `Sources/BMOLib/Resources/danish-examples.json` (~3.3 MB, ~42k pairs), built by `scripts/build-danish-examples.py` from Tatoeba's per-language exports (CC BY 2.0 FR; credited in the README and the file's `_source`; each row keeps its Tatoeba id for attribution). Danish sentences of 3–12 words with an English translation (the first linked one). Shipped in the app, offline. To refresh, re-run the script and commit the JSON

**DanishExamples** (Sources/BMOLib/DanishExamples.swift) — `example(danish:english:forms:)`, with the table indexed by Danish word on first use (`DanishExamples.bundled`)
- The sentence must use the card's Danish: a single word (or "at"/"en"/"et" + word, via `DanishWordClassService.query`), matched whole ("Fuji-bjerget" needs both parts in order, not just "bjerget"), or one of its `forms` (multi-word forms like "har løbet" by their last word); a 2–3 word phrase must appear in order. Longer phrases get nothing
- Its English must contain a word of the card's English (stop words dropped; prefix match for 3+ letters, exact for shorter, so "go" ≠ "good"). This keeps the card's sense: tør/dry doesn't get "Tør næsen" (wipe). No sense word → nothing
- Ranking: no frequent Tatoeba names (Tom, Mary…), then 4–8 words, then shortest, then table order (deterministic)

**Flow** — in `exportForDanki()`, one detached task works out forms (`danishInflections`) and then examples (`danishExamples`, on cards carrying those forms, so a sentence can match any form) for cards without an example. After the await the list is read *again* (cards may have been bookmarked or removed meanwhile) and both results are applied by id; `AnkiCardList.setDanishExample` saves only onto a card with none (never replaces, so a future edit sticks) and bumps `updatedAt`. Saved once, together

## User Notifications

**Notifier** (Sources/BMOLib/Notifier.swift) — `@MainActor` singleton over `UNUserNotificationCenter` (replaces the deprecated `NSUserNotification`), used for hotkey/Services errors and the accessibility prompt
- `configure()` runs early in `applicationDidFinishLaunching` to set the delegate and register the `ACCESSIBILITY_REQUIRED` category ("Open Settings" action; clicking the banner does the same)
- Authorization is requested lazily on the first notification, so the system prompt appears then, not at launch
- `UNUserNotificationCenter.current()` crashes outside an app bundle, so when running the bare `.build/release/BMO` binary notifications are only logged via `NSLog`

## Swift 6 Concurrency

The codebase uses strict concurrency:
- TranslationService is Sendable
- NetworkClient protocol is Sendable
- ViewModel is @MainActor
- ServiceProvider is @MainActor (required for safe service handling)
- Async/await used throughout
- SpeechDelegate uses @unchecked Sendable (required for AVSpeechSynthesizerDelegate)
