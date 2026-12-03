import SwiftUI
import UniformTypeIdentifiers
import KeyboardCore

extension UTType {
    /// Hex's words file. Hex owns and exports the type; TabForge declares it
    /// as an imported type so the file opens whether or not Hex is installed.
    static let hexWords = UTType(importedAs: "anomaly.hex.words", conformingTo: .json)
}

/// The person's words: terms the keyboard never corrects, and replacements
/// applied to dictated text. The lists can be shared as a words file that
/// Hex also reads and writes.
struct WordsView: View {
    @Environment(PreferencesStore.self) private var preferences
    @State private var newWord = ""
    @State private var addingReplacement = false
    @State private var heard = ""
    @State private var write = ""
    @State private var importing = false
    @State private var exporting = false
    @State private var review: WordsImportReview?
    @State private var status: String?
    @State private var beforeImport: WordsSnapshot?

    private static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    var body: some View {
        @Bindable var preferences = preferences
        List {
            Section {
                HStack {
                    TextField("Add a word or name", text: $newWord)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onSubmit(addWord)
                        .accessibilityIdentifier("words.new")
                    Button("Add", action: addWord)
                        .disabled(UserVocabulary.cleaned(newWord) == nil)
                        .accessibilityIdentifier("words.add")
                }
                ForEach(preferences.settings.vocabulary, id: \.self) { term in
                    Text(term).font(.system(.body, design: .monospaced))
                }
                .onDelete { offsets in
                    var terms = preferences.settings.vocabulary
                    terms.remove(atOffsets: offsets)
                    preferences.settings.vocabulary = terms
                }
            } header: { Text("Your words") } footer: {
                Text("TabForge never corrects these, offers them as suggestions, and restores their capitals when you type them in lowercase. Up to \(UserVocabulary.maximumTerms) words. Words you add from the keyboard’s suggestion bar stay in the keyboard unless you turn on “Save added words to the app” there, which needs Full Access.")
            }
            Section {
                Toggle("Include programming terms", isOn: $preferences.settings.starterVocabulary)
                    .accessibilityIdentifier("words.starter")
            } footer: {
                Text("A built-in list of \(UserVocabulary.starter.terms.count) common terms such as GitHub, TypeScript and kubectl, written for TabForge. Turn it off to rely on your own list.")
            }
            Section {
                ForEach(preferences.settings.replacements, id: \.heard) { pair in
                    LabeledContent(pair.heard) { Text(pair.write).font(.system(.body, design: .monospaced)) }
                }
                .onDelete { offsets in
                    var pairs = preferences.settings.replacements
                    pairs.remove(atOffsets: offsets)
                    preferences.settings.replacements = pairs
                }
                Button("Add a replacement", systemImage: "plus") { heard = ""; write = ""; addingReplacement = true }
                    .accessibilityIdentifier("words.addReplacement")
            } header: { Text("Replacements after dictation") } footer: {
                Text("When TabForge hears the words on the left, it writes the text on the right. Replacements apply to dictated text only, never to what you type.")
            }
            Section {
                Button("Import a words file…", systemImage: "square.and.arrow.down") { importing = true }
                    .accessibilityIdentifier("words.import")
                Button("Export my words…", systemImage: "square.and.arrow.up") { exporting = true }
                    .disabled(preferences.settings.vocabulary.isEmpty && preferences.settings.replacements.isEmpty)
                    .accessibilityIdentifier("words.export")
                if beforeImport != nil {
                    Button("Undo the last import", systemImage: "arrow.uturn.backward", role: .destructive, action: undoImport)
                        .accessibilityIdentifier("words.undoImport")
                }
                if let status {
                    Text(status).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("words.status")
                }
            } header: { Text("Share") } footer: {
                Text("TabForge reads and writes the open .hexwords format from the Hex project, so one list can serve both apps. It also reads a plain text file with one word per line. An import only adds; you review what a file would add before anything changes. Files are read on this device and are not kept.")
            }
        }
        .navigationTitle("Your words")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .alert("Add a replacement", isPresented: $addingReplacement) {
            TextField("When I say", text: $heard).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Write", text: $write).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Add", action: addReplacement)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("For example, when you say “tab forge”, write “TabForge”. Leave the second field empty to drop a filler word.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.hexWords, .json, .plainText]) { result in
            guard case .success(let url) = result else { return }
            open(url)
        }
        .fileExporter(
            isPresented: $exporting,
            document: WordsDocument(data: WordsFile.write(
                vocabulary: preferences.settings.vocabulary, replacements: preferences.settings.replacements,
                appVersion: Self.appVersion).data),
            contentType: .hexWords, defaultFilename: "tabforge-words"
        ) { result in
            if case .success = result { status = "Exported your words." }
        }
        .sheet(item: $review) { review in
            WordsImportReviewView(review: review, settings: preferences.settings) { merge in
                beforeImport = WordsSnapshot(vocabulary: preferences.settings.vocabulary, replacements: preferences.settings.replacements)
                var settings = preferences.settings
                settings.vocabulary = merge.vocabulary
                settings.replacements = merge.replacements
                preferences.settings = settings
                status = merge.summary
            }
        }
    }

    private func addWord() {
        guard let term = UserVocabulary.cleaned(newWord) else { return }
        var vocabulary = UserVocabulary(preferences.settings.vocabulary)
        if vocabulary.add(term) {
            preferences.settings.vocabulary = vocabulary.terms
            status = nil
        } else {
            status = vocabulary.contains(term) ? "“\(term)” is already on your list." : "Your list is full."
        }
        newWord = ""
    }

    private func addReplacement() {
        // The same checks an imported file's entries go through.
        guard let replacement = WordsFile.replacement(heard: heard, write: write) else {
            status = "That replacement can’t be used. It needs one to \(WordsFile.maximumWords) words to hear."
            return
        }
        var pairs = preferences.settings.replacements
        if let index = pairs.firstIndex(where: { WordsFile.key($0.heard) == WordsFile.key(replacement.heard) }) {
            pairs[index] = replacement
        } else if pairs.count < WordsFile.maximumReplacements {
            pairs.append(replacement)
        } else {
            status = "Your replacements list is full."
            return
        }
        preferences.settings.replacements = pairs
        status = nil
    }

    private func undoImport() {
        guard let snapshot = beforeImport else { return }
        var settings = preferences.settings
        settings.vocabulary = snapshot.vocabulary
        settings.replacements = snapshot.replacements
        preferences.settings = settings
        beforeImport = nil
        status = "The last import was undone."
    }

    /// Reads a chosen file. It is untrusted: the reader bounds its size and
    /// shape, and nothing is added until the person confirms the review.
    private func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let handle = try? FileHandle(forReadingFrom: url) else { status = "That file couldn’t be opened."; return }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: WordsFile.maximumBytes + 1) else { status = "That file couldn’t be read."; return }
        let name = url.lastPathComponent
        let isPlainText = ["txt", "text"].contains(url.pathExtension.lowercased())
        if isPlainText {
            guard data.count <= WordsFile.maximumBytes, let text = String(data: data, encoding: .utf8) else {
                status = WordsFile.Refusal.notUTF8.message; return
            }
            review = WordsImportReview(name: name, contents: WordsFile.contents(plainText: text))
            return
        }
        switch WordsFile.read(data) {
        case .success(let contents): review = WordsImportReview(name: name, contents: contents)
        case .failure(let refusal): status = refusal.message
        }
    }
}

private struct WordsSnapshot {
    var vocabulary: [String]
    var replacements: [WordReplacement]
}

struct WordsImportReview: Identifiable {
    let id = UUID()
    var name: String
    var contents: WordsFile.Contents
}

/// What a file would add, shown before anything changes.
private struct WordsImportReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let review: WordsImportReview
    let settings: KeyboardSettings
    let apply: (WordsFile.Merge) -> Void
    @State private var includeVocabulary = true
    @State private var includeReplacements = true
    @State private var preferFile = false

    private var merge: WordsFile.Merge {
        WordsFile.merge(review.contents, vocabulary: settings.vocabulary, replacements: settings.replacements,
                        includeVocabulary: includeVocabulary, includeReplacements: includeReplacements, preferFile: preferFile)
    }

    var body: some View {
        let merge = merge
        NavigationStack {
            List {
                Section {
                    LabeledContent("File", value: review.name)
                    if let app = review.contents.madeByApp {
                        LabeledContent("Made by", value: [app, review.contents.madeByVersion].compactMap { $0 }.joined(separator: " "))
                    }
                    if review.contents.isNewerVersion {
                        Text("This file was made for a newer version of the format. TabForge reads the parts it understands.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("What this adds") {
                    Toggle("Words (\(review.contents.vocabulary.count) in the file)", isOn: $includeVocabulary)
                    Toggle("Replacements (\(review.contents.replacements.count) in the file)", isOn: $includeReplacements)
                    LabeledContent("New words", value: "\(merge.addedTerms)")
                    LabeledContent("New replacements", value: "\(merge.addedReplacements)")
                    LabeledContent("Already on your lists", value: "\(merge.alreadyThere)")
                    if merge.overLimit > 0 { LabeledContent("Left out because a list is full", value: "\(merge.overLimit)") }
                    if !review.contents.skipped.isEmpty {
                        LabeledContent("Entries TabForge can’t use", value: "\(review.contents.skipped.count)")
                    }
                }
                if !merge.clashes.isEmpty {
                    Section {
                        Toggle("Use the file’s version", isOn: $preferFile)
                        ForEach(merge.clashes, id: \.heard) { clash in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(clash.heard).font(.headline)
                                Text("Yours: \(clash.mine)").font(.footnote)
                                Text("File: \(clash.theirs)").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } header: { Text("Replacements that differ from yours") } footer: {
                        Text("Yours are kept unless you choose the file’s version.")
                    }
                }
                if !review.contents.skipped.isEmpty {
                    Section("Skipped entries") {
                        ForEach(Array(review.contents.skipped.prefix(50).enumerated()), id: \.offset) { _, skipped in
                            LabeledContent(skipped.path, value: skipped.reason.message)
                                .font(.footnote)
                        }
                    }
                }
            }
            .navigationTitle("Review the file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { apply(merge); dismiss() }
                        .disabled(!merge.changesAnything && !(preferFile && !merge.clashes.isEmpty))
                        .accessibilityIdentifier("words.review.add")
                }
            }
        }
    }
}

private struct WordsDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.hexWords, .json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
