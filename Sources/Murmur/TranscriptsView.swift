import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The Murmur library window: liquid-glass sidebar + top bar + a spacious note
/// editor. Folds in recording, search, favorites/trash, edit, copy, save,
/// summarize, export.
struct TranscriptsView: View {
    @ObservedObject var store: TranscriptStore
    @ObservedObject var recorder: MeetingRecorder
    @ObservedObject var files: FileTranscriber
    var onOpenSettings: () -> Void = {}

    @State private var tab: LibraryTab = .allNotes
    @State private var selectedID: UUID?
    @State private var search = ""
    @State private var editMode = false
    @State private var editTitle = ""
    @State private var editText = ""
    @State private var editSummary = ""
    /// The id of the note currently being summarized, if any — tracked per-note
    /// (not a single shared bool) so switching notes mid-summarize can't let a
    /// stale AI summary land on the wrong note, and so unrelated notes' buttons
    /// don't appear disabled while one summary is in flight.
    @State private var summarizingID: UUID?
    @State private var pendingDelete: TranscriptSession?
    @State private var confirmEmptyTrash = false

    private var selected: TranscriptSession? { store.sessions.first { $0.id == selectedID } }

    // Shared design-system palette (solid surfaces, blue accent).
    private var windowBG: Color { Theme.surface }
    private var panelBG: Color { Theme.card }
    private var barBG: Color { Theme.sidebar }
    private var chipBG: Color { Theme.control }
    private var textPrimary: Color { Theme.textPrimary }
    private var textSecondary: Color { Theme.textSecondary }
    private var accent: Color { Theme.accent }
    private var hair: Color { Theme.hair }

    var body: some View {
        ZStack {
            ambientBackground
            HStack(spacing: 0) {
                sidebar
                Rectangle().fill(hair).frame(width: 1)
                VStack(spacing: 0) {
                    topBar
                    Rectangle().fill(hair).frame(height: 1)
                    content
                }
            }
        }
        .frame(minWidth: 940, minHeight: 620)
        .onChange(of: files.lastSavedID) { id in
            if let id { tab = .allNotes; if let s = store.sessions.first(where: { $0.id == id }) { select(s) } }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.isFileURL), files.progress == nil else { return false }
            files.start(url)
            return true
        }
        .alert("Couldn’t Transcribe the File", isPresented: Binding(get: { files.error != nil }, set: { if !$0 { files.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(files.error ?? "") }
        .onChange(of: recorder.lastSavedID) { id in
            if let id { tab = .allNotes; if let s = store.sessions.first(where: { $0.id == id }) { select(s) } }
        }
        .alert(pendingDelete?.isTrashed == true ? "Delete Permanently?" : "Move to Trash?",
               isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { s in
            Button(s.isTrashed ? "Delete Forever" : "Move to Trash", role: .destructive) {
                if s.isTrashed { store.delete(s.id) } else { store.trash(s.id) }
                if selectedID == s.id { selectedID = nil }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { s in
            Text(s.isTrashed
                 ? "“\(s.title)” will be permanently deleted. This can't be undone."
                 : "“\(s.title)” will be moved to Trash and deleted automatically after 7 days.")
        }
        .alert("Empty Trash?", isPresented: $confirmEmptyTrash) {
            Button("Empty Trash", role: .destructive) { store.emptyTrash(); selectedID = nil }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All items in Trash will be permanently deleted. This can't be undone.")
        }
    }

    private var ambientBackground: some View {
        windowBG.ignoresSafeArea()
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            workspaceHeader

            Button(action: { recorder.toggle() }) {
                HStack(spacing: 8) {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "plus")
                        .font(.system(size: 14, weight: .semibold))
                    Text(recorder.isRecording ? "Stop • \(timeString(recorder.elapsed))" : "New Transcription")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(recorder.isRecording ? AnyShapeStyle(Color.red.opacity(0.9)) : AnyShapeStyle(Theme.brandGradient), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("new-transcription-button")

            if let progress = files.progress {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(files.fileName).font(.system(size: 12, weight: .medium)).foregroundStyle(textPrimary)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Cancel") { files.cancel() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(accent)
                    }
                    ProgressView(value: progress).accessibilityLabel("Transcribing \(files.fileName)")
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            } else {
                sidebarFooterRow(icon: "waveform.badge.plus", title: "Transcribe a File…") { chooseFile() }
                    .help("Turn an audio or video file into a note. You can also drop the file on this window.")
                    .accessibilityIdentifier("transcribe-file-button")
            }

            VStack(spacing: 2) {
                ForEach(LibraryTab.allCases) { t in navRow(t) }
            }
            .padding(.top, 4)

            listSection

            Divider().opacity(0.4)
            sidebarFooterRow(icon: "gearshape", title: "Settings") { onOpenSettings() }
                .accessibilityIdentifier("open-settings-button")
            Text("Murmur \(appVersionString)").font(.system(size: 11)).foregroundStyle(textSecondary.opacity(0.7)).padding(.leading, 12).padding(.top, 2)
        }
        .padding(12)
        .frame(width: 250)
        .background(barBG)
    }

    private var workspaceHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.brandGradient).frame(width: 34, height: 34)
                Image(systemName: "waveform").foregroundStyle(.white).font(.system(size: 16, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Murmur").font(.system(size: 14, weight: .semibold)).foregroundStyle(textPrimary)
                Text("Personal Notes").font(.system(size: 11)).foregroundStyle(textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
    }

    private func navRow(_ t: LibraryTab) -> some View {
        Button(action: { tab = t; selectedID = nil }) {
            HStack(spacing: 10) {
                Image(systemName: t.icon).frame(width: 20).font(.system(size: 14))
                Text(t.title).font(.system(size: 13, weight: tab == t ? .semibold : .regular))
                Spacer()
                let n = store.count(for: t)
                if n > 0 {
                    Text("\(n)").font(.system(size: 11, weight: .medium)).foregroundStyle(textSecondary)
                }
            }
            .foregroundStyle(tab == t ? accent : textSecondary)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background {
                if tab == t { RoundedRectangle(cornerRadius: 10).fill(accent.opacity(0.16)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nav-tab-\(t.id)")
    }

    private var listSection: some View {
        let items = store.filtered(search, tab: tab)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tab == .allNotes ? "RECENT" : tab.title.uppercased())
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(textSecondary.opacity(0.7)).tracking(1)
                Spacer()
                if tab == .trash && !items.isEmpty {
                    Button(action: { confirmEmptyTrash = true }) {
                        Text("Empty").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.error)
                    }.buttonStyle(.plain).accessibilityIdentifier("empty-trash-button")
                }
            }
            .padding(.horizontal, 10).padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(items) { s in listRow(s) }
                    if items.isEmpty {
                        Text(tab == .trash ? "Trash is empty." : "Nothing here yet.")
                            .font(.system(size: 12)).foregroundStyle(textSecondary)
                            .frame(maxWidth: .infinity).padding(.top, 24)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func listRow(_ s: TranscriptSession) -> some View {
        Button(action: { select(s) }) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if s.isFavorite && tab != .favorites {
                        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow)
                    }
                    Text(s.title).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selectedID == s.id ? accent : textPrimary).lineLimit(1)
                }
                HStack(spacing: 5) {
                    Text(relativeDate(s.updatedAt)).font(.system(size: 10)).foregroundStyle(textSecondary)
                    if tab == .trash, let d = store.daysLeftInTrash(s) {
                        Text("· \(d)d left").font(.system(size: 10)).foregroundStyle(Theme.error.opacity(0.8))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background {
                if selectedID == s.id { RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.14)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("note-row-\(s.id)")
    }

    private func sidebarFooterRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 20).font(.system(size: 14))
                Text(title).font(.system(size: 13))
                Spacer()
            }
            .foregroundStyle(textSecondary)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            Text("Murmur").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.brandGradientH)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(textSecondary)
                TextField("Search notes…", text: $search).textFieldStyle(.plain).font(.system(size: 13))
                    .accessibilityIdentifier("search-field")
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(maxWidth: 280)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))

            Spacer()

            if selected != nil {
                topAction("doc.on.doc", "Copy") { copy(editText) }
                topAction("square.and.arrow.up", "Export") { if let s = selected { export(s) } }
                if let s = selected, let segments = s.segments {
                    topAction("captions.bubble", "Export Subtitles") { exportSubtitles(segments, name: s.title) }
                }
                if SummaryService.isAvailable {
                    topAction(summarizingID == selected?.id ? "hourglass" : "sparkles", "Summarize") { if let s = selected { summarize(s) } }
                }
                Divider().frame(height: 18).opacity(0.4)
                Button(action: { toggleEdit() }) {
                    HStack(spacing: 6) {
                        Image(systemName: editMode ? "checkmark" : "pencil").font(.system(size: 13, weight: .semibold))
                        Text(editMode ? "Done" : "Edit").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(accent)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(accent.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("edit-toggle-button")
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(barBG)
    }

    private func topAction(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(textSecondary)
                .frame(width: 34, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
        .accessibilityIdentifier("top-action-\(help.lowercased())")
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        if recorder.isRecording {
            liveView
        } else if let s = selected {
            noteEditor(s)
        } else {
            emptyView
        }
    }

    private var liveView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Circle().fill(Color.red).frame(width: 10, height: 10)
                    Text("Recording").font(.system(size: 22, weight: .bold)).foregroundStyle(textPrimary)
                    Text(timeString(recorder.elapsed)).font(.system(size: 14, design: .monospaced)).foregroundStyle(textSecondary)
                    Spacer()
                    Text(recorder.capturesLabel).font(.system(size: 11)).foregroundStyle(textSecondary)
                    Button(action: { recorder.stop() }) {
                        Text("Stop & Save").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Capsule().fill(Color.red.opacity(0.9)))
                    }.buttonStyle(.plain)
                }
                Text(recorder.liveText.isEmpty ? "Listening… speak, or play audio from any app." : recorder.liveText)
                    .font(.system(size: 17)).foregroundStyle(recorder.liveText.isEmpty ? textSecondary : textPrimary)
                    .lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .padding(40)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func noteEditor(_ s: TranscriptSession) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                article(s)
                    .frame(maxWidth: 820)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32).padding(.horizontal, 24)
            }
        }
    }

    private func article(_ s: TranscriptSession) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            // Metadata + quick actions
            HStack(spacing: 10) {
                metaChip(icon: "clock", text: fullDate(s.createdAt))
                if s.duration > 0 { metaChip(text: timeString(s.duration)) }
                metaChip(icon: s.fileName != nil ? "waveform" : s.source == .meeting ? "person.2" : "mic", text: s.sourceLabel)
                Spacer()
                iconChip(s.isFavorite ? "star.fill" : "star", tint: s.isFavorite ? .yellow : textSecondary, id: "favorite-button") { store.toggleFavorite(s.id) }
                if s.isTrashed {
                    iconChip("arrow.uturn.backward", tint: textSecondary, id: "restore-button") { store.restore(s.id) }
                    iconChip("trash", tint: .red, id: "delete-button") { pendingDelete = s }
                } else {
                    iconChip("trash", tint: .red, id: "delete-button") { pendingDelete = s }
                }
            }

            // Title
            if editMode {
                TextField("Title", text: $editTitle).textFieldStyle(.plain)
                    .font(.system(size: 34, weight: .bold)).foregroundStyle(textPrimary)
                    .accessibilityIdentifier("note-title-field")
            } else {
                Text(editTitle.isEmpty ? "Untitled" : editTitle)
                    .font(.system(size: 34, weight: .bold)).foregroundStyle(textPrimary)
            }

            // AI summary card
            if !editSummary.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("AI Summary", systemImage: "sparkles")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                    Text(editSummary).font(.system(size: 14)).foregroundStyle(textPrimary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16).fill(accent.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(accent.opacity(0.25), lineWidth: 1))
            } else if SummaryService.isAvailable {
                Button(action: { summarize(s) }) {
                    Label(summarizingID == s.id ? "Summarizing…" : "Generate AI summary", systemImage: "sparkles")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(accent.opacity(0.14)))
                }.buttonStyle(.plain).disabled(summarizingID == s.id)
            }

            Rectangle().fill(hair).frame(height: 1)

            // Transcript body
            if editMode {
                TextEditor(text: $editText)
                    .font(.system(size: 17)).foregroundStyle(textPrimary)
                    .scrollContentBackground(.hidden).frame(minHeight: 320)
                    .accessibilityIdentifier("note-text-editor")
            } else {
                Text(editText)
                    .font(.system(size: 17)).foregroundStyle(textPrimary)
                    .lineSpacing(7).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
        }
        .padding(36)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(panelBG))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(hair, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 20, y: 8)
    }

    private var emptyView: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform").font(.system(size: 44)).foregroundStyle(Theme.brandGradient)
            Text("Select a note, or start a new transcription").font(.system(size: 15)).foregroundStyle(textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("empty-state-view")
    }

    private func metaChip(icon: String? = nil, text: String) -> some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 12)).foregroundStyle(accent) }
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(textSecondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func iconChip(_ icon: String, tint: Color, id: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(tint)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }.buttonStyle(.plain)
            .accessibilityIdentifier(id ?? icon)
    }

    // MARK: - Actions

    private func select(_ s: TranscriptSession) {
        selectedID = s.id
        editMode = false
        editTitle = s.title; editText = s.text; editSummary = s.summary
    }

    private func toggleEdit() {
        if editMode, let s = selected { saveEdits(s) }
        editMode.toggle()
    }

    private func saveEdits(_ s: TranscriptSession) {
        var u = s; u.title = editTitle; u.text = editText; u.summary = editSummary
        store.update(u)
    }

    private func summarize(_ s: TranscriptSession) {
        summarizingID = s.id
        let textAtRequestTime = editText
        Task {
            let result = await SummaryService.summarize(textAtRequestTime)
            await MainActor.run {
                if summarizingID == s.id { summarizingID = nil }
                // If the user navigated to a different note while the on-device
                // model was working, don't let this summary land on it — only
                // persist and display it if `s` is still what's selected.
                guard selectedID == s.id else { return }
                if let result { editSummary = result; saveEdits(s) }
            }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func markdown(for s: TranscriptSession) -> String {
        var md = "# \(editTitle.isEmpty ? "Untitled" : editTitle)\n\n"
        md += "_\(fullDate(s.createdAt)) · \(s.sourceLabel)"
        if s.duration > 0 { md += " · \(timeString(s.duration))" }
        md += "_\n\n"
        if !editSummary.isEmpty { md += "## Summary\n\n\(editSummary)\n\n" }
        md += "## Transcript\n\n\(editText)\n"
        return md
    }

    private func export(_ s: TranscriptSession) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(editTitle.isEmpty ? "transcript" : editTitle).md"
        var types: [UTType] = [.plainText]
        if let md = UTType(filenameExtension: "md") { types.insert(md, at: 0) }
        panel.allowedContentTypes = types
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let isMd = ["md", "markdown"].contains(url.pathExtension.lowercased())
            try? (isMd ? markdown(for: s) : editText).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.message = "Choose an audio or video file with English speech."
        panel.begin { if $0 == .OK, let url = panel.url { files.start(url) } }
    }

    /// Subtitles keep the original words and timings, whatever was edited in the note.
    private func exportSubtitles(_ segments: [TranscriptSegment], name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(name).srt"
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do { try Subtitles.srt(segments).write(to: url, atomically: true, encoding: .utf8) } catch { NSAlert(error: error).runModal() }
        }
    }

    // MARK: - Formatting

    private func timeString(_ t: TimeInterval) -> String { let s = Int(t); return String(format: "%d:%02d", s / 60, s % 60) }
    private func relativeDate(_ d: Date) -> String { let f = RelativeDateTimeFormatter(); f.unitsStyle = .short; return f.localizedString(for: d, relativeTo: Date()) }
    private func fullDate(_ d: Date) -> String { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f.string(from: d) }

    private var appVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
}
