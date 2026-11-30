import Foundation
import os

/// One request owns one result. Replacing the request drops its results and cancels its worker.
final class PerformerAssetLoad<Value: Sendable>
{
    private let result = OSAllocatedUnfairLock(initialState: Optional<Result<Value, Error>>.none)
    private let worker: Task<Void, Never>

    init(_ load: @escaping @Sendable () async throws -> Value)
    {
        worker = Task.detached(priority: .userInitiated) { [result] in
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

    func poll() -> Result<Value, Error>?
    {
        result.withLock { $0 }
    }
}
