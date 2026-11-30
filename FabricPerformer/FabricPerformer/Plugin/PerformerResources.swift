import PerformerCore
import Fabric
import Foundation

enum PerformerResourceError: LocalizedError
{
    case invalidMotionArchiveURL
    case invalidMotionFrame
    case invalidTrackID
    case missingTracks

    var errorDescription: String?
    {
        switch self
        {
            case .invalidMotionArchiveURL:
                return "Choose a compact CoMotion v3 recording (.bin)."
            case .invalidTrackID:
                return "Track ID must be an unsigned decimal number."
            case .missingTracks:
                return "Track ID requires a CoMotion recording with its matching track file."
            case .invalidMotionFrame:
                return "The Motion Frame input does not contain a valid motion frame."
        }
    }
}

enum PerformerResources
{
    static let defaultHumanURL = Bundle(for: FabricPerformerPlugin.self).url(forResource: "DefaultHuman", withExtension: "usdz")

    private static let defaultHumanImport = Task.detached(priority: .userInitiated) {
        guard let url = defaultHumanURL
        else { throw CharacterModelError.resources("The default Human USDZ is missing.") }
        return try await CharacterModelImport.load(url)
    }

    static func defaultHumanModel() async throws -> CharacterModelImport
    {
        try await defaultHumanImport.value
    }

    static func resolveFileURL(_ url: URL?, relativeTo directory: URL?) -> URL?
    {
        guard let url, url.scheme == nil, let directory,
              let resolved = URL(string: url.relativeString, relativeTo: directory)?.absoluteURL
        else { return url }
        return resolved.standardizedFileURL
    }

    static func fileURLForSaving(_ url: URL?, relativeTo directory: URL?, storeAbsolutePath: Bool) -> URL?
    {
        guard let url, let resolvedURL = resolveFileURL(url, relativeTo: directory), resolvedURL.isFileURL
        else { return url }
        if storeAbsolutePath { return resolvedURL.standardizedFileURL }
        // Keep existing relative URLs as written. They travel with the scene.
        guard url.isFileURL || url.relativeString.hasPrefix("/") else { return url }

        let reference = resolvedURL.fileReference(relativeTo: directory)
        guard !reference.hasPrefix("file://") else { return resolvedURL.standardizedFileURL }

        // Escape literal percent signs and colons when encoding a relative file URL.
        let allowedCharacters = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "%:"))
        guard let encodedPath = reference.addingPercentEncoding(withAllowedCharacters: allowedCharacters),
              let relativeURL = URL(string: encodedPath)
        else { return resolvedURL.standardizedFileURL }
        return relativeURL
    }

    static func motionArchive(_ url: URL, includeTracks: Bool = false, includeFace: Bool = false) throws -> MocapArchiveReader
    {
        guard url.isFileURL else { throw PerformerResourceError.invalidMotionArchiveURL }
        let properties = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
        guard properties.isRegularFile == true, url.pathExtension.lowercased() == "bin"
        else { throw PerformerResourceError.invalidMotionArchiveURL }
        return try MocapArchiveReader(archiveURL: url, includeTracks: includeTracks, includeFace: includeFace)
    }
}
