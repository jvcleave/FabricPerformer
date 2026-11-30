import Foundation
import os

/// Holds one immutable import for all active users of a file. The lock guards
/// source identity. File I/O and waiting happen outside it.
final class CharacterModelSource: Sendable
{
    private struct Entry: Sendable
    {
        weak var source: CharacterModelSource?
    }

    private static let sources = OSAllocatedUnfairLock(initialState: [URL: Entry]())

    let url: URL
    private let pendingImport = OSAllocatedUnfairLock(initialState: Optional<Task<CharacterModelImport, Error>>.none)

    // A connected inspector can publish a reference on an inactive Switch branch.
    // Start the import when the model or its inspector targets are actually requested.
    private var importTask: Task<CharacterModelImport, Error>
    {
        pendingImport.withLock { task in
            if let task { return task }
            let started = Task.detached(priority: .userInitiated) { [url] in try await CharacterModelImport.load(url) }
            task = started
            return started
        }
    }

    private init(url: URL)
    {
        self.url = url
    }

    static func source(for url: URL) -> CharacterModelSource
    {
        sources.withLock { sources in
            if let source = sources[url]?.source { return source }
            sources = sources.filter { $0.value.source != nil }
            let source = CharacterModelSource(url: url)
            sources[url] = Entry(source: source)
            return source
        }
    }

    func load() throws -> CharacterModelImport
    {
        try PerformerResources.waitForSource { try await self.importTask.value }
    }

    func inspectorTargets() async throws -> [CharacterInspectorSettings.Target]
    {
        try await importTask.value.inspectorTargets
    }
}
