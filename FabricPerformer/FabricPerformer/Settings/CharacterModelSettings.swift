import Fabric
import Foundation

public struct CharacterModelSettings: NodeSettings
{
    public var characterModelURL: URL?
    public var motionArchiveURL: URL?
    var storeAbsoluteModelPath: Bool?
    var storeAbsoluteArchivePath: Bool?

    public init(characterModelURL: URL? = nil, motionArchiveURL: URL? = nil)
    {
        self.characterModelURL = characterModelURL
        self.motionArchiveURL = motionArchiveURL
    }

    func resolvingSources(relativeTo directory: URL?) -> Self
    {
        var settings = self
        settings.characterModelURL = PerformerResources.resolveFileURL(characterModelURL, relativeTo: directory)
        settings.motionArchiveURL = PerformerResources.resolveFileURL(motionArchiveURL, relativeTo: directory)
        return settings
    }

    func savingSources(relativeTo directory: URL?) -> Self
    {
        var settings = self
        settings.characterModelURL = PerformerResources.fileURLForSaving(
            characterModelURL,
            relativeTo: directory,
            storeAbsolutePath: storeAbsoluteModelPath == true
        )
        settings.motionArchiveURL = PerformerResources.fileURLForSaving(
            motionArchiveURL,
            relativeTo: directory,
            storeAbsolutePath: storeAbsoluteArchivePath == true
        )
        return settings
    }
}
