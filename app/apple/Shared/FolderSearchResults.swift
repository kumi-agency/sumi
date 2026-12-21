import SumiReaderKit
import SwiftUI

/// The results of a folder search, file by file, or what Pro would add when
/// it is locked. Shown in place of the file list while a search is typed.
struct FolderSearchResults: View {
    @ObservedObject var search: FolderSearchModel
    @ObservedObject var pro: ProStore
    /// Opens a file at a block.
    let open: (URL, UInt64) -> Void
    /// Opens the SumiApp Pro screen.
    let showPro: () -> Void

    var body: some View {
        if !pro.isUnlocked {
            locked
        } else if search.results.isEmpty {
            VStack(spacing: 8) {
                if search.isSearching {
                    ProgressView()
                } else {
                    Text("No Results")
                        .font(.headline)
                    Text("No file in this folder has “\(search.query.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("searchEmpty")
        } else {
            List {
                Section {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("searchSummary")
                }
                ForEach(search.results) { result in
                    Section {
                        ForEach(result.hits) { hit in
                            Button {
                                open(result.url, hit.blockId)
                            } label: {
                                HitRow(hit: hit)
                            }
                            .buttonStyle(.plain)
                        }
                        if result.matchCount > result.hits.count {
                            Text("\(result.matchCount - result.hits.count) more in this file")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Label(result.path, systemImage: "doc.text")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .accessibilityIdentifier("searchResults")
        }
    }

    private var summary: String {
        let files = search.results.count
        let matches = search.reachedLimit ? "\(search.matchCount)+" : "\(search.matchCount)"
        return "\(matches) \(search.matchCount == 1 ? "match" : "matches") in \(files) \(files == 1 ? "file" : "files")"
    }

    private var locked: some View {
        VStack(spacing: 10) {
            Image(systemName: ProFeature.folderSearch.systemImage)
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text(ProFeature.folderSearch.title)
                .font(.headline)
            Text("Searching every file of a folder is part of SumiApp Pro. Find in a document stays free.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Learn About SumiApp Pro", action: showPro)
                .accessibilityIdentifier("searchShowPro")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Keeps the button's own identifier.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("searchLocked")
    }
}

/// One hit: the heading of its section and the text around the match, with
/// the match in bold.
private struct HitRow: View {
    let hit: SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let heading = hit.heading, !heading.isEmpty {
                Text(heading)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(snippet)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var snippet: AttributedString {
        let text = hit.snippet as NSString
        let before = text.substring(to: hit.match.location)
        let match = text.substring(with: hit.match)
        let after = text.substring(from: hit.match.location + hit.match.length)
        var bold = AttributedString(match)
        bold.font = .body.bold()
        bold.foregroundColor = .accentColor
        return AttributedString(before) + bold + AttributedString(after)
    }
}
