import Fabric
import Foundation
import Metal
import Satin

/// Each cast member owns its pose and material overrides, even when two members share a USDZ.
final class StageCharacter
{
    private final class Model
    {
        let source: CharacterModelSource
        var loading: PerformerAssetLoad<CharacterModelRenderable.Prepared>?
        var renderable: Result<CharacterModelRenderable, Error>?

        init(url: URL, device: MTLDevice)
        {
            source = CharacterModelSource.source(for: url)
            loading = PerformerAssetLoad { [source] in
                try await CharacterModelRenderable.Prepared(model: source.load(), device: device)
            }
        }
    }

    private var current: Model?
    // Keep the last alternative warm for a Switch that changes on every beat.
    private var previous: Model?
    var renderable: CharacterModelRenderable? { try? current?.renderable?.get() }
    var isLoading: Bool { current?.loading != nil }

    func detach(from parent: Object)
    {
        if let renderable { parent.remove(renderable.object) }
        current = nil
        previous = nil
    }

    /// Returns true when a different mesh needs the current frame's pose.
    func update(value: PortValue?, directory: URL?, parent: Object, context: Context, forExport: Bool) throws -> Bool
    {
        guard let reference = try CharacterReference(value: value) else
        {
            let changed = current != nil
            detach(from: parent)
            return changed
        }
        let url = try reference.fileURL(relativeTo: directory)
        let changed = current?.source.url != url
        if changed
        {
            if let renderable { parent.remove(renderable.object) }
            let next = previous?.source.url == url ? previous : Model(url: url, device: context.device)
            previous = current
            current = next
        }
        guard let current else { return changed }
        let ready = current.loading?.poll(forExport: forExport)
        if let ready
        {
            current.loading = nil
            current.renderable = Result { try CharacterModelRenderable(context: context, prepared: ready.get()) }
        }
        if changed || ready != nil, let model = try current.renderable?.get()
        {
            model.clear()
            parent.add(model.object)
        }
        renderable?.setOverrides(reference.overrides)
        return changed || ready != nil
    }
}
