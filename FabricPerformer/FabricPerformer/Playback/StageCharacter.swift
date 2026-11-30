import Fabric
import Foundation
import Satin

/// Each cast member owns its pose and material overrides, even when two members share a USDZ.
final class StageCharacter
{
    private struct Model
    {
        let source: CharacterModelSource
        let renderable: Result<CharacterModelRenderable, Error>
    }

    private var current: Model?
    // Keep the last alternative warm for a Switch that changes on every beat.
    private var previous: Model?
    var renderable: CharacterModelRenderable? { try? current?.renderable.get() }

    func detach(from parent: Object)
    {
        if let renderable { parent.remove(renderable.object) }
        current = nil
        previous = nil
    }

    /// Returns true when a different mesh needs the current frame's pose.
    func update(value: PortValue?, directory: URL?, parent: Object, context: Context) throws -> Bool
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
            let next: Model
            if let previous, previous.source.url == url { next = previous }
            else
            {
                let source = CharacterModelSource.source(for: url)
                next = Model(source: source, renderable: Result { try CharacterModelRenderable(context: context, model: source.load()) })
            }
            previous = current
            current = next
            let model = try next.renderable.get()
            model.clear()
            parent.add(model.object)
        }
        renderable?.setOverrides(reference.overrides)
        return changed
    }
}
