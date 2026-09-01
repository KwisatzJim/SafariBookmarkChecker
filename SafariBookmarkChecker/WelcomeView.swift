import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WelcomeView: View {
    @State private var isChoosingFile = false
    @State private var importedFile: ImportedFile?
    @State private var importError: String?

    var body: some View {
        Group {
            if let importedFile {
                BookmarkListView(importedFile: importedFile) {
                    isChoosingFile = true
                }
            } else {
                VStack(spacing: 28) {
                    Image(systemName: "bookmark.square.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.blue)

                    VStack(spacing: 10) {
                        Text("Safari Bookmark Checker")
                            .font(.largeTitle.bold())

                        Text("Find broken bookmarks without changing your original Safari data.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    HStack(alignment: .top, spacing: 32) {
                        WorkflowStep(number: 1, title: "Export", detail: "Export your bookmarks from Safari as an HTML file.")
                        WorkflowStep(number: 2, title: "Check and edit", detail: "Review broken links and make corrections safely.")
                        WorkflowStep(number: 3, title: "Save", detail: "Export a cleaned file that Safari can import.")
                    }
                    .frame(maxWidth: 640)

                    Button("Choose Safari Bookmarks File…") {
                        isChoosingFile = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Text("Your original bookmark file will never be modified.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(48)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fileImporter(
            isPresented: $isChoosingFile,
            allowedContentTypes: [.html],
            allowsMultipleSelection: false
        ) { result in
            importSelectedFile(result)
        }
        .alert("Couldn’t Open Bookmark File", isPresented: importErrorIsPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "An unknown error occurred.")
        }
    }

    private var importErrorIsPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private func importSelectedFile(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }

            let didStartAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                throw ImportError.emptyFile
            }

            let bookmarks = try BookmarkHTMLParser().parse(data)
            importedFile = ImportedFile(
                name: url.lastPathComponent,
                byteCount: data.count,
                originalData: data,
                bookmarks: bookmarks
            )
        } catch {
            importedFile = nil
            importError = error.localizedDescription
        }
    }
}

private struct ImportedFile {
    let name: String
    let byteCount: Int
    let originalData: Data
    let bookmarks: [Bookmark]

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
    }
}

private struct BookmarkListView: View {
    let importedFile: ImportedFile
    let chooseDifferentFile: () -> Void
    @State private var bookmarks: [Bookmark]
    @State private var selectedBookmarkIDs: Set<Bookmark.ID> = []
    @State private var bookmarkBeingEdited: Bookmark?
    @State private var bookmarksPendingDeletion: [Bookmark] = []
    @State private var filter: BookmarkFilter = .all
    @State private var searchText = ""
    @State private var folderSelection: FolderSelection = .all
    @State private var duplicateCounts: [Bookmark.ID: Int]
    @State private var checkResults: [Bookmark.ID: BookmarkCheckResult] = [:]
    @State private var checkingBookmarkIDs: Set<Bookmark.ID> = []
    @State private var completedCheckCount = 0
    @State private var checkTotalCount = 0
    @State private var isCheckingAll = false
    @State private var isCancellingBatch = false
    @State private var batchCheckTask: Task<Void, Never>?
    @State private var exportDocument: BookmarkHTMLDocument?
    @State private var isExporting = false
    @State private var exportError: String?
    @State private var exportReceipt: ExportReceipt?
    @State private var hasUnexportedChanges = false
    @State private var isConfirmingDiscard = false

    private var selectedBookmark: Bookmark? {
        guard selectedBookmarkIDs.count == 1, let selectedID = selectedBookmarkIDs.first else {
            return nil
        }
        return bookmarks.first { $0.id == selectedID }
    }

    private var isChecking: Bool {
        !checkingBookmarkIDs.isEmpty
    }

    private var selectedRedirectDestination: URL? {
        guard let selectedBookmark else { return nil }
        return checkResults[selectedBookmark.id]?.redirectDestination
    }

    private var filteredBookmarks: [Bookmark] {
        let counts = duplicateCounts
        return bookmarks.filter { bookmark in
            guard folderSelection.includes(bookmark.folderPath) else { return false }
            guard filter.includes(
                checkResults[bookmark.id],
                isDuplicate: counts[bookmark.id] != nil
            ) else { return false }

            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return true }

            return bookmark.title.localizedCaseInsensitiveContains(query)
                || bookmark.url.absoluteString.localizedCaseInsensitiveContains(query)
        }
    }

    init(importedFile: ImportedFile, chooseDifferentFile: @escaping () -> Void) {
        self.importedFile = importedFile
        self.chooseDifferentFile = chooseDifferentFile
        _bookmarks = State(initialValue: importedFile.bookmarks)
        _duplicateCounts = State(
            initialValue: BookmarkDuplicateDetector().duplicateCounts(for: importedFile.bookmarks)
        )
    }

    var body: some View {
        NavigationSplitView {
            FolderSidebar(
                bookmarks: bookmarks,
                selection: $folderSelection
            )
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } detail: {
            VStack(spacing: 0) {
                HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bookmarks")
                        .font(.title.bold())
                    Text(headerSummary)
                        .foregroundStyle(.secondary)

                    if hasUnexportedChanges {
                        Label("Unexported changes", systemImage: "circle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                }

                    Spacer()

                Picker("Show", selection: $filter) {
                    ForEach(BookmarkFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .frame(width: 150)

                Menu("Bookmark") {
                    Button("Open in Safari") {
                        if let selectedBookmark {
                            NSWorkspace.shared.open(selectedBookmark.url)
                        }
                    }
                    .disabled(selectedBookmark == nil)

                    Button("Edit…") {
                        bookmarkBeingEdited = selectedBookmark
                    }
                    .disabled(selectedBookmark == nil || isChecking)

                    if selectedRedirectDestination != nil {
                        Button("Use Redirected Address") {
                            useSelectedRedirect()
                        }
                        .disabled(isChecking)
                    }

                    Divider()

                    Button(deleteButtonTitle, role: .destructive) {
                        bookmarksPendingDeletion = bookmarks.filter { selectedBookmarkIDs.contains($0.id) }
                    }
                    .disabled(selectedBookmarkIDs.isEmpty || isChecking)
                }

                Menu("Check") {
                    Button("Check Selected") {
                        checkSelectedBookmark()
                    }
                    .disabled(selectedBookmark == nil || isChecking)

                    Button("Check Shown (\(filteredBookmarks.count))") {
                        checkBookmarks(filteredBookmarks)
                    }
                    .disabled(isChecking || filteredBookmarks.isEmpty)

                    Button("Check All (\(bookmarks.count))") {
                        checkBookmarks(bookmarks)
                    }
                    .disabled(isChecking)
                }

                Menu("File") {
                    Button("Export Cleaned File…") {
                        prepareExport()
                    }
                    .disabled(isChecking)

                    Button("Choose a Different File…") {
                        requestDifferentFile()
                    }
                    .disabled(isChecking)
                }
                }
                .padding()

                if isCheckingAll {
                    HStack(spacing: 16) {
                        ProgressView(
                            value: Double(completedCheckCount),
                            total: Double(checkTotalCount)
                        ) {
                            Text(isCancellingBatch
                                 ? "Cancelling…"
                                 : "Checked \(completedCheckCount) of \(checkTotalCount)")
                        }

                        Button("Cancel", role: .cancel) {
                            cancelBatchCheck()
                        }
                        .disabled(isCancellingBatch)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 10)
                }

                Divider()

                Table(filteredBookmarks, selection: $selectedBookmarkIDs) {
                TableColumn("Name") { bookmark in
                    Text(bookmark.title)
                        .lineLimit(1)
                }
                .width(min: 180, ideal: 260)

                TableColumn("Address") { bookmark in
                    Text(bookmark.url.absoluteString)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                .width(min: 300, ideal: 440)

                TableColumn("Status") { bookmark in
                    BookmarkStatusView(
                        result: checkResults[bookmark.id],
                        isChecking: checkingBookmarkIDs.contains(bookmark.id)
                    )
                }
                .width(min: 130, ideal: 170)

                TableColumn("Duplicates") { bookmark in
                    if let count = duplicateCounts[bookmark.id] {
                        Label("\(count) copies", systemImage: "square.on.square")
                            .foregroundStyle(.orange)
                    } else {
                        Text("—")
                            .foregroundStyle(.tertiary)
                    }
                }
                .width(min: 90, ideal: 110)
                }
                .id(tablePresentationID)
            }
        }
        .sheet(item: $bookmarkBeingEdited) { bookmark in
            BookmarkEditorView(bookmark: bookmark) { updatedBookmark in
                updateBookmark(updatedBookmark)
                bookmarkBeingEdited = nil
            } onCancel: {
                bookmarkBeingEdited = nil
            }
        }
        .alert(
            deletionDialogTitle,
            isPresented: deletionConfirmationIsPresented,
        ) {
            Button("Cancel", role: .cancel) {
                bookmarksPendingDeletion = []
            }
            Button("Delete", role: .destructive) {
                deletePendingBookmarks()
            }
        } message: {
            Text(deletionConfirmationMessage)
        }
        .onChange(of: filter) {
            selectedBookmarkIDs = []
        }
        .onChange(of: searchText) {
            selectedBookmarkIDs = []
        }
        .onChange(of: folderSelection) {
            selectedBookmarkIDs = []
        }
        .searchable(text: $searchText, prompt: "Search names and addresses")
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .html,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success(let url):
                hasUnexportedChanges = false
                exportReceipt = makeExportReceipt(filename: url.lastPathComponent)
            case .failure(let error):
                exportError = error.localizedDescription
            }
            exportDocument = nil
        }
        .alert("Couldn’t Export Bookmarks", isPresented: exportErrorIsPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "An unknown error occurred.")
        }
        .alert(
            "Cleaned File Exported",
            isPresented: exportReceiptIsPresented,
            presenting: exportReceipt
        ) { _ in
            Button("OK", role: .cancel) {
                exportReceipt = nil
            }
        } message: { receipt in
            Text(receipt.message)
        }
        .alert("Discard Unexported Changes?", isPresented: $isConfirmingDiscard) {
            Button("Cancel", role: .cancel) {}
            Button("Discard Changes", role: .destructive) {
                hasUnexportedChanges = false
                chooseDifferentFile()
            }
        } message: {
            Text("Your edits and deletions have not been exported. Choosing another file will discard them.")
        }
        .onChange(of: hasUnexportedChanges, initial: true) {
            UnexportedChangesTracker.shared.hasChanges = hasUnexportedChanges
        }
        .background(WindowCloseGuard())
    }

    private func checkSelectedBookmark() {
        guard let selectedBookmark else { return }
        checkingBookmarkIDs.insert(selectedBookmark.id)

        Task {
            let result = await BookmarkValidator().check(selectedBookmark)
            checkResults[selectedBookmark.id] = result
            checkingBookmarkIDs.remove(selectedBookmark.id)
        }
    }

    private func checkBookmarks(_ bookmarksToCheck: [Bookmark]) {
        guard !bookmarksToCheck.isEmpty else { return }
        completedCheckCount = 0
        checkTotalCount = bookmarksToCheck.count
        isCheckingAll = true
        isCancellingBatch = false
        checkingBookmarkIDs = Set(bookmarksToCheck.map(\.id))

        batchCheckTask = Task {
            let batchSize = 6

            for startIndex in stride(from: 0, to: bookmarksToCheck.count, by: batchSize) {
                guard !Task.isCancelled else { break }
                let endIndex = min(startIndex + batchSize, bookmarksToCheck.count)
                let batch = Array(bookmarksToCheck[startIndex..<endIndex])

                await withTaskGroup(of: (Bookmark.ID, BookmarkCheckResult).self) { group in
                    for bookmark in batch {
                        group.addTask {
                            let result = await BookmarkValidator().check(bookmark)
                            return (bookmark.id, result)
                        }
                    }

                    for await (bookmarkID, result) in group {
                        guard !Task.isCancelled else {
                            group.cancelAll()
                            break
                        }
                        checkResults[bookmarkID] = result
                        checkingBookmarkIDs.remove(bookmarkID)
                        completedCheckCount += 1
                    }
                }
            }

            checkingBookmarkIDs = []
            isCheckingAll = false
            isCancellingBatch = false
            batchCheckTask = nil
        }
    }

    private func cancelBatchCheck() {
        isCancellingBatch = true
        batchCheckTask?.cancel()
    }

    private func updateBookmark(_ updatedBookmark: Bookmark) {
        guard let index = bookmarks.firstIndex(where: { $0.id == updatedBookmark.id }) else {
            return
        }

        let existingBookmark = bookmarks[index]
        guard existingBookmark != updatedBookmark else { return }
        bookmarks[index] = updatedBookmark
        checkResults.removeValue(forKey: updatedBookmark.id)
        hasUnexportedChanges = true
        refreshDuplicateCounts()
    }

    private func useSelectedRedirect() {
        guard
            let selectedBookmark,
            let destination = selectedRedirectDestination
        else {
            return
        }

        updateBookmark(Bookmark(
            id: selectedBookmark.id,
            sourceIndex: selectedBookmark.sourceIndex,
            folderPath: selectedBookmark.folderPath,
            title: selectedBookmark.title,
            url: destination
        ))
    }

    private var headerSummary: String {
        let source = "\(importedFile.name) • \(importedFile.formattedSize)"
        if filter == .all
            && folderSelection == .all
            && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(bookmarks.count) bookmarks from \(source)"
        }
        return "Showing \(filteredBookmarks.count) of \(bookmarks.count) bookmarks • \(folderSelection.title) • \(source)"
    }

    private var tablePresentationID: TablePresentationID {
        TablePresentationID(
            filter: filter,
            folderSelection: folderSelection,
            searchText: searchText
        )
    }

    private var deletionConfirmationIsPresented: Binding<Bool> {
        Binding(
            get: { !bookmarksPendingDeletion.isEmpty },
            set: { if !$0 { bookmarksPendingDeletion = [] } }
        )
    }

    private var deleteButtonTitle: String {
        selectedBookmarkIDs.count > 1 ? "Delete \(selectedBookmarkIDs.count)…" : "Delete…"
    }

    private var deletionConfirmationMessage: String {
        if bookmarksPendingDeletion.count == 1, let bookmark = bookmarksPendingDeletion.first {
            return "“\(bookmark.title)” will be removed from this working copy. Your original Safari export will not be changed."
        }
        return "\(bookmarksPendingDeletion.count) bookmarks will be removed from this working copy. Your original Safari export will not be changed."
    }

    private var deletionDialogTitle: String {
        bookmarksPendingDeletion.count == 1 ? "Delete Bookmark?" : "Delete \(bookmarksPendingDeletion.count) Bookmarks?"
    }

    private func deletePendingBookmarks() {
        let deletedIDs = Set(bookmarksPendingDeletion.map(\.id))
        bookmarks.removeAll { deletedIDs.contains($0.id) }
        for bookmarkID in deletedIDs {
            checkResults.removeValue(forKey: bookmarkID)
            checkingBookmarkIDs.remove(bookmarkID)
        }
        selectedBookmarkIDs = []
        bookmarksPendingDeletion = []
        hasUnexportedChanges = true
        refreshDuplicateCounts()
    }

    private var exportFilename: String {
        let sourceName = (importedFile.name as NSString).deletingPathExtension
        return "\(sourceName)-cleaned.html"
    }

    private var exportErrorIsPresented: Binding<Bool> {
        Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )
    }

    private func prepareExport() {
        do {
            exportDocument = try BookmarkHTMLDocument(
                originalData: importedFile.originalData,
                originalBookmarks: importedFile.bookmarks,
                editedBookmarks: bookmarks
            )
            isExporting = true
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func requestDifferentFile() {
        if hasUnexportedChanges {
            isConfirmingDiscard = true
        } else {
            chooseDifferentFile()
        }
    }

    private func refreshDuplicateCounts() {
        duplicateCounts = BookmarkDuplicateDetector().duplicateCounts(for: bookmarks)
    }

    private var exportReceiptIsPresented: Binding<Bool> {
        Binding(
            get: { exportReceipt != nil },
            set: { if !$0 { exportReceipt = nil } }
        )
    }

    private func makeExportReceipt(filename: String) -> ExportReceipt {
        let currentBySourceIndex = Dictionary(uniqueKeysWithValues: bookmarks.compactMap { bookmark in
            bookmark.sourceIndex.map { ($0, bookmark) }
        })
        let originalWithSourceIndex = importedFile.bookmarks.compactMap { bookmark -> (Int, Bookmark)? in
            guard let sourceIndex = bookmark.sourceIndex else { return nil }
            return (sourceIndex, bookmark)
        }
        let deletedCount = originalWithSourceIndex.count - currentBySourceIndex.count
        let editedCount = originalWithSourceIndex.reduce(into: 0) { count, entry in
            let (sourceIndex, original) = entry
            guard let current = currentBySourceIndex[sourceIndex] else { return }
            if current.title != original.title || current.url != original.url {
                count += 1
            }
        }

        return ExportReceipt(
            filename: filename,
            retainedCount: bookmarks.count,
            editedCount: editedCount,
            deletedCount: max(0, deletedCount)
        )
    }
}

private struct ExportReceipt {
    let filename: String
    let retainedCount: Int
    let editedCount: Int
    let deletedCount: Int

    var message: String {
        "Saved \(filename) with \(retainedCount) bookmarks: \(editedCount) edited and \(deletedCount) deleted. Your original file and Safari bookmarks remain unchanged."
    }
}

private struct TablePresentationID: Hashable {
    let filter: BookmarkFilter
    let folderSelection: FolderSelection
    let searchText: String
}

private enum FolderSelection: Hashable {
    case all
    case folder([String])
    case unfiled

    var title: String {
        switch self {
        case .all: "All Bookmarks"
        case .folder(let path): path.joined(separator: " › ")
        case .unfiled: "No Folder"
        }
    }

    func includes(_ path: [String]) -> Bool {
        switch self {
        case .all: true
        case .folder(let selectedPath): path == selectedPath
        case .unfiled: path.isEmpty
        }
    }
}

private struct FolderNode: Identifiable {
    let name: String
    let path: [String]
    var children: [FolderNode] = []
    var bookmarkCount = 0

    var id: String { path.joined(separator: "\u{1F}") }
    var outlineChildren: [FolderNode]? { children.isEmpty ? nil : children }
}

private struct FolderSidebar: View {
    let bookmarks: [Bookmark]
    @Binding var selection: FolderSelection
    @State private var folderNodes: [FolderNode]
    @State private var unfiledCount: Int

    init(bookmarks: [Bookmark], selection: Binding<FolderSelection>) {
        self.bookmarks = bookmarks
        _selection = selection
        _folderNodes = State(initialValue: Self.makeFolderNodes(from: bookmarks))
        _unfiledCount = State(initialValue: bookmarks.count { $0.folderPath.isEmpty })
    }

    var body: some View {
        List(selection: $selection) {
            Label("All Bookmarks (\(bookmarks.count))", systemImage: "books.vertical")
                .tag(FolderSelection.all)

            if unfiledCount > 0 {
                Label("No Folder (\(unfiledCount))", systemImage: "bookmark")
                    .tag(FolderSelection.unfiled)
            }

            OutlineGroup(folderNodes, children: \.outlineChildren) { node in
                Label("\(node.name) (\(node.bookmarkCount))", systemImage: "folder")
                    .tag(FolderSelection.folder(node.path))
            }
        }
        .navigationTitle("Folders")
        .onChange(of: bookmarks) {
            folderNodes = Self.makeFolderNodes(from: bookmarks)
            unfiledCount = bookmarks.count { $0.folderPath.isEmpty }
        }
    }

    private static func makeFolderNodes(from bookmarks: [Bookmark]) -> [FolderNode] {
        var roots: [FolderNode] = []
        for path in Set(bookmarks.map(\.folderPath).filter { !$0.isEmpty }).sorted(by: pathSort) {
            insert(path: path, into: &roots)
        }
        updateCounts(in: &roots, bookmarks: bookmarks)
        return roots
    }

    private static func pathSort(_ left: [String], _ right: [String]) -> Bool {
        left.joined(separator: "\u{1F}").localizedCaseInsensitiveCompare(
            right.joined(separator: "\u{1F}")
        ) == .orderedAscending
    }

    private static func insert(path: [String], into nodes: inout [FolderNode], depth: Int = 0) {
        guard depth < path.count else { return }
        let partialPath = Array(path.prefix(depth + 1))

        if let index = nodes.firstIndex(where: { $0.name == path[depth] }) {
            insert(path: path, into: &nodes[index].children, depth: depth + 1)
        } else {
            var node = FolderNode(name: path[depth], path: partialPath)
            insert(path: path, into: &node.children, depth: depth + 1)
            nodes.append(node)
            nodes.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    private static func updateCounts(in nodes: inout [FolderNode], bookmarks: [Bookmark]) {
        for index in nodes.indices {
            nodes[index].bookmarkCount = bookmarks.count { bookmark in
                bookmark.folderPath.starts(with: nodes[index].path)
            }
            updateCounts(in: &nodes[index].children, bookmarks: bookmarks)
        }
    }
}

private enum BookmarkFilter: String, CaseIterable, Identifiable {
    case all
    case duplicates
    case broken
    case redirected
    case uncertain
    case working
    case notChecked

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "All"
        case .duplicates: "Duplicates"
        case .broken: "Broken"
        case .redirected: "Redirected"
        case .uncertain: "Uncertain"
        case .working: "Working"
        case .notChecked: "Not Checked"
        }
    }

    func includes(_ result: BookmarkCheckResult?, isDuplicate: Bool) -> Bool {
        switch (self, result) {
        case (.all, _): true
        case (.duplicates, _): isDuplicate
        case (.notChecked, nil): true
        case (.broken, .broken): true
        case (.redirected, .redirected): true
        case (.working, .working): true
        case (.uncertain, .restricted),
             (.uncertain, .rateLimited),
             (.uncertain, .serverError),
             (.uncertain, .timedOut),
             (.uncertain, .networkError): true
        default: false
        }
    }
}

private struct BookmarkEditorView: View {
    let bookmark: Bookmark
    let onSave: (Bookmark) -> Void
    let onCancel: () -> Void
    @State private var title: String
    @State private var address: String

    private var validatedURL: URL? {
        guard
            let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            url.host != nil
        else {
            return nil
        }
        return url
    }

    init(
        bookmark: Bookmark,
        onSave: @escaping (Bookmark) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.bookmark = bookmark
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: bookmark.title)
        _address = State(initialValue: bookmark.url.absoluteString)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Edit Bookmark")
                .font(.title2.bold())

            Form {
                TextField("Name", text: $title)
                TextField("Address", text: $address)
            }
            .formStyle(.grouped)

            if validatedURL == nil {
                Label("Enter a complete address beginning with http:// or https://", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    guard let validatedURL else { return }
                    let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(Bookmark(
                        id: bookmark.id,
                        sourceIndex: bookmark.sourceIndex,
                        folderPath: bookmark.folderPath,
                        title: cleanedTitle.isEmpty ? validatedURL.absoluteString : cleanedTitle,
                        url: validatedURL
                    ))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(validatedURL == nil)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

private struct BookmarkStatusView: View {
    let result: BookmarkCheckResult?
    let isChecking: Bool

    var body: some View {
        if isChecking {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking…")
            }
        } else if let result {
            Label(result.label, systemImage: iconName(for: result))
                .foregroundStyle(color(for: result))
                .lineLimit(1)
        } else {
            Text("Not checked")
                .foregroundStyle(.secondary)
        }
    }

    private func iconName(for result: BookmarkCheckResult) -> String {
        switch result {
        case .working: "checkmark.circle.fill"
        case .redirected: "arrow.right.circle.fill"
        case .restricted, .rateLimited: "exclamationmark.triangle.fill"
        case .broken, .serverError, .timedOut, .networkError: "xmark.circle.fill"
        }
    }

    private func color(for result: BookmarkCheckResult) -> Color {
        switch result {
        case .working: .green
        case .redirected: .blue
        case .restricted, .rateLimited: .orange
        case .broken, .serverError, .timedOut, .networkError: .red
        }
    }
}

private enum ImportError: LocalizedError {
    case emptyFile

    var errorDescription: String? {
        "The selected file is empty. Please choose the HTML file exported by Safari."
    }
}

private struct WorkflowStep: View {
    let number: Int
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.blue, in: Circle())

            Text(title)
                .font(.headline)

            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}
