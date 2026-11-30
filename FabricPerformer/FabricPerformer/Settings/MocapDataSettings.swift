import Fabric
import Foundation

public struct MocapDataSettings: NodeSettings
{
    public var motionArchiveURL: URL?
    var storeAbsoluteArchivePath: Bool?

    public init(motionArchiveURL: URL? = nil)
    {
        self.motionArchiveURL = motionArchiveURL
    }

    func resolvingArchive(relativeTo directory: URL?) -> Self
    {
        Self(motionArchiveURL: PerformerResources.resolveFileURL(motionArchiveURL, relativeTo: directory))
    }

    func savingArchive(relativeTo directory: URL?) -> Self
    {
        var settings = self
        settings.motionArchiveURL = PerformerResources.fileURLForSaving(
            motionArchiveURL,
            relativeTo: directory,
            storeAbsolutePath: storeAbsoluteArchivePath == true
        )
        return settings
    }
}
