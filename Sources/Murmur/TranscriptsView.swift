import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The Murmur library window: liquid-glass sidebar + top bar + a spacious note
/// editor. Folds in recording, search, favorites/trash, edit, copy, save,
/// summarize, export.
struct TranscriptsView: View {
    @ObservedObject var store: TranscriptStore
    @ObservedObject var recorder: MeetingRecorder
    var onOpenSettings: () -> Void = {}

    @State private var tab: LibraryTab = .allNotes
    @State private var selectedID: UUID?
    @State private var search = ""
    @State private var editMode = false
    @State private var editTitle = ""
    @State private var editText = ""
    @State private var editSummary = ""
    @State private var isSummarizing = false
    @State private var pendingDelete: TranscriptSession?
    @State private var confirmEmptyTrash = false

    private var selected: TranscriptSession? { store.sessions.first { $0.id == selectedID } }

    // Lifted, theme-aware palette (brighter in dark mode).
    @Environment(\.colorScheme) private var scheme
    private var isDark: Bool { scheme == .dark }
    private var windowBG: Color { isDark ? Color(hex: 0x26262C) : Color(hex: 0xF4F5FB) }
    private var panelBG: Color { isDark ? Color(hex: 0x34353E) : Color.white.opacity(0.85) }
    private var barBG: Color { isDark ? Color(hex: 0x2E2F38) : Color.white.opacity(0.72) }
    private var chipBG: Color { isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.05) }
    private var textPrimary: Color { isDark ? Color(hex: 0xF4F5F8) : Color(hex: 0x111C2D) }
    private var textSecondary: Color { isDark ? Color(hex: 0xBFC0CB) : Color(hex: 0x464554) }
    private var accent: Color { isDark ? Color(hex: 0xC0C1FF) : Theme.primary }
    private var hair: Color { isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08) }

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
        ZStack {
            // Adaptive base so the window matches the system light/dark theme.
            windowBG
            RadialGradient(colors: [Theme.primary.opacity(0.10), .clear], center: .init(x: 0.15, y: 0.4), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Theme.secondary.opacity(0.08), .clear], center: .init(x: 0.85, y: 0.2), startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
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

            VStack(spacing: 2) {
                ForEach(LibraryTab.allCases) { t in navRow(t) }
            }
            .padding(.top, 4)

            listSection

            Divider().opacity(0.4)
            sidebarFooterRow(icon: "gearshape", title: "Settings") { onOpenSettings() }
            Text("Murmur 1.0").font(.system(size: 11)).foregroundStyle(textSecondary.opacity(0.7)).padding(.leading, 12).padding(.top, 2)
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
                if tab == t { RoundedRectangle(cornerRadius: 10).fill(accent.opacity(isDark ? 0.20 : 0.12)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                    }.buttonStyle(.plain)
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
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(maxWidth: 280)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))

            Spacer()

            if selected != nil {
                topAction("doc.on.doc", "Copy") { copy(editText) }
                topAction("square.and.arrow.up", "Export") { if let s = selected { export(s) } }
                if SummaryService.isAvailable {
                    topAction(isSummarizing ? "hourglass" : "sparkles", "Summarize") { if let s = selected { summarize(s) } }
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
        .buttonStyle(.plain).help(help)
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
                metaChip(icon: s.source == .meeting ? "person.2" : "mic", text: s.source.label)
                Spacer()
                iconChip(s.isFavorite ? "star.fill" : "star", tint: s.isFavorite ? .yellow : textSecondary) { store.toggleFavorite(s.id) }
                if s.isTrashed {
                    iconChip("arrow.uturn.backward", tint: textSecondary) { store.restore(s.id) }
                    iconChip("trash", tint: .red) { pendingDelete = s }
                } else {
                    iconChip("trash", tint: .red) { pendingDelete = s }
                }
            }

            // Title
            if editMode {
                TextField("Title", text: $editTitle).textFieldStyle(.plain)
                    .font(.system(size: 34, weight: .bold)).foregroundStyle(textPrimary)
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
                .background(RoundedRectangle(cornerRadius: 16).fill(accent.opacity(isDark ? 0.16 : 0.08)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(accent.opacity(0.25), lineWidth: 1))
            } else if SummaryService.isAvailable {
                Button(action: { summarize(s) }) {
                    Label(isSummarizing ? "Summarizing…" : "Generate AI summary", systemImage: "sparkles")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(accent.opacity(0.14)))
                }.buttonStyle(.plain).disabled(isSummarizing)
            }

            Rectangle().fill(hair).frame(height: 1)

            // Transcript body
            if editMode {
                TextEditor(text: $editText)
                    .font(.system(size: 17)).foregroundStyle(textPrimary)
                    .scrollContentBackground(.hidden).frame(minHeight: 320)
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

    private func iconChip(_ icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(tint)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }.buttonStyle(.plain)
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
        isSummarizing = true
        Task {
            let result = await SummaryService.summarize(editText)
            await MainActor.run {
                isSummarizing = false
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
        md += "_\(fullDate(s.createdAt)) · \(s.source.label)"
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

    // MARK: - Formatting

    private func timeString(_ t: TimeInterval) -> String { let s = Int(t); return String(format: "%d:%02d", s / 60, s % 60) }
    private func relativeDate(_ d: Date) -> String { let f = RelativeDateTimeFormatter(); f.unitsStyle = .short; return f.localizedString(for: d, relativeTo: Date()) }
    private func fullDate(_ d: Date) -> String { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f.string(from: d) }
}
