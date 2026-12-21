import Foundation
import SumiReaderKit

/// A folder open for reading: the Markdown files in it and the one being
/// read. The list follows changes on disk.
final class FolderModel: ObservableObject {
    enum State: Equatable {
        case loading, ready
        /// The folder is gone, or the app can no longer read it.
        case unavailable
    }

    private static let selections = FolderSelections()
    #if os(iOS)
    private static let sizeLimit = DocumentReading.maximumSize
    #else
    private static let sizeLimit = Int.max
    #endif

    /// The folder's path, as the window was opened with.
    let path: String
    @Published private(set) var state: State = .loading
    @Published private(set) var listing = FolderListing.empty
    /// The file being read.
    @Published private(set) var selection: URL?
    @Published private(set) var document: ReaderModel?
    /// Why the selected file could not be read.
    @Published private(set) var loadError: String?
    /// The folders shown open in the list.
    @Published var expanded: Set<URL> = []

    private let access: FolderAccess
    private var root: URL { URL(fileURLWithPath: path, isDirectory: true) }
    private var scanGeneration = 0
    private var loadGeneration = 0
    #if os(macOS)
    private var watcher: FolderWatcher?
    #endif

    init(path: String, access: FolderAccess) {
        self.path = path
        self.access = access
    }

    var name: String { root.lastPathComponent }
    var parentURL: URL { root.deletingLastPathComponent() }

    /// Gets access to the folder, lists it and shows a file: the one read
    /// last time, a README or the first one.
    func open() {
        access.startAccess(covering: root)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue,
              !FileAccess.isDenied(root)
        else {
            state = .unavailable
            return
        }
        #if os(macOS)
        watcher = FolderWatcher(url: root) { [weak self] in self?.rescan() }
        #endif
        rescan()
    }

    /// Lists the folder again, off the main thread.
    func rescan() {
        let root = self.root
        scanGeneration += 1
        let generation = scanGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let listing = FolderListing.scan(root)
            DispatchQueue.main.async {
                guard let self, self.scanGeneration == generation else { return }
                if listing != self.listing { self.listing = listing }
                if self.state != .ready { self.state = .ready }
                if self.selection == nil {
                    let saved = Self.selections.file(in: root).flatMap(listing.file(matching:))
                    self.select(saved ?? listing.defaultFile)
                }
            }
        }
    }

    /// Whether `url` is one of the listed files.
    func contains(_ url: URL) -> Bool {
        listing.file(matching: url) != nil
    }

    /// Handles a click in the list: a file is shown, a folder opens or
    /// closes.
    func choose(_ url: URL?) {
        guard let url else { return }
        if listing.isFolder(url) {
            if expanded.contains(url) { expanded.remove(url) } else { expanded.insert(url) }
        } else {
            select(url)
        }
    }

    /// Shows a listed file, at the heading of `fragment` if given.
    func select(_ url: URL?, fragment: String? = nil) {
        select(url, place: fragment.map(ReaderModel.Place.anchor))
    }

    /// Shows a listed file at a block, such as a search result.
    func select(_ url: URL?, block: UInt64) {
        select(url, place: .block(block))
    }

    private func select(_ url: URL?, place: ReaderModel.Place?) {
        guard let url, let file = listing.file(matching: url) else { return }
        expanded.formUnion(listing.folders(containing: file))
        if file == selection {
            if let place { document?.go(to: place) }
            return
        }
        selection = file
        load(file, place: place)
    }

    func isExpanded(_ folder: URL) -> Bool { expanded.contains(folder) }

    func setExpanded(_ folder: URL, _ isExpanded: Bool) {
        if isExpanded { expanded.insert(folder) } else { expanded.remove(folder) }
    }

    private func load(_ file: URL, place: ReaderModel.Place?) {
        let root = self.root
        loadGeneration += 1
        let generation = loadGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Through a file coordinator, so that a file in iCloud Drive is
            // downloaded first.
            let result = Result { try DocumentReading.read(file, limit: Self.sizeLimit) }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation else { return }
                switch result {
                case .success(let text):
                    let model = ReaderModel(text: text, fileURL: file)
                    if let place { model.show(place) }
                    self.loadError = nil
                    self.document = model
                    Self.selections.setFile(file, in: root)
                case .failure(let error):
                    self.document = nil
                    self.loadError = error.localizedDescription
                }
            }
        }
    }
}
