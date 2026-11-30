import Foundation
import os

/// One request owns one result. Replacing the request drops its results and cancels its worker.
final class PerformerAssetLoad<Value: Sendable>
{
    private let result = OSAllocatedUnfairLock(initialState: Optional<Result<Value, Error>>.none)
    private let completion = DispatchGroup()
    private let worker: Task<Void, Never>

    init(_ load: @escaping @Sendable () async throws -> Value)
    {
        completion.enter()
        worker = Task.detached(priority: .userInitiated) { [result, completion] in
            defer { completion.leave() }
            do
            {
                try Task.checkCancellation()
                let value = try await load()
                result.withLock { $0 = .success(value) }
            }
            catch { result.withLock { $0 = .failure(error) } }
        }
    }

    deinit { worker.cancel() }

    /// Live frames only sample readiness. The offline renderer must deliver a complete frame.
    func poll(forExport: Bool) -> Result<Value, Error>?
    {
        if forExport { completion.wait() }
        return result.withLock { $0 }
    }
}
