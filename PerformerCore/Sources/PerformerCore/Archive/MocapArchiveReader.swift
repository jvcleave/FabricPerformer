import Foundation
import MocapData

public enum MocapArchiveReaderError: LocalizedError, Equatable, Sendable
{
    case unsupportedVersion
    case invalidHeader(String)
    case exceedsSizeLimit

    public var errorDescription: String?
    {
        switch self
        {
            case .unsupportedVersion: return "Choose a compact v3 motion capture."
            case let .invalidHeader(message): return message
            case .exceedsSizeLimit: return "The capture exceeds the archive size limit."
        }
    }
}

public struct MocapArchiveReader: Sendable
{
    public let metadata: MocapArchiveMetadata
    public let frameCount: Int
    public let failedFrameCount: Int

    private enum RigFrames: Sendable
    {
        case indexed(RigMotionArchiveReader)
        case tracked(RigMotionArchive, RigMotionTracks)

        func frame(_ index: Int) throws -> RigMotionFrame
        {
            switch self
            {
                case let .indexed(reader): return try reader.frame(at: index)
                case let .tracked(archive, _): return archive.frames[index]
            }
        }
    }
    private let rigFrames: RigFrames
    private let faceTrack: MocapFaceTrack?

    public var tracks: RigMotionTracks?
    {
        guard case let .tracked(_, tracks) = rigFrames else { return nil }
        return tracks
    }

    public var duration: TimeInterval
    {
        TimeInterval(frameCount) / TimeInterval(metadata.encodedFrameRate)
    }

    public init(archiveURL: URL, includeTracks: Bool = false, includeFace: Bool = false) throws
    {
        let file = archiveURL.resolvingSymlinksInPath()
        let properties = try file.resourceValues(forKeys: [.fileSizeKey])
        guard let size = properties.fileSize, size <= MocapData.MocapArchiveFormat.maximumArchiveByteCount
        else { throw MocapArchiveReaderError.exceedsSizeLimit }
        let stem = archiveURL.deletingPathExtension().lastPathComponent
        let prefix: String
        if stem == "frames" || stem == "mocap" { prefix = "" }
        else if stem.hasSuffix("-mocap") { prefix = String(stem.dropLast("mocap".count)) }
        else { prefix = stem + "-" }

        let directory = archiveURL.deletingLastPathComponent()
        let companion = includeTracks ? directory.appending(path: prefix + RigMotionTracks.fileName) : nil
        let faceFile = includeFace ? directory.appending(path: prefix + "face-track.plist") : nil
        try self.init(data: Data(contentsOf: file, options: .mappedIfSafe), companion: companion, faceFile: faceFile)
    }

    public init(data: Data) throws
    {
        try self.init(data: data, companion: nil, faceFile: nil)
    }

    private init(data: Data, companion: URL?, faceFile: URL?) throws
    {
        guard data.count <= MocapData.MocapArchiveFormat.maximumArchiveByteCount else
        {
            throw MocapArchiveReaderError.exceedsSizeLimit
        }

        guard data.count >= 8 else { throw MocapArchiveCodecError.truncated }
        let version = data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        guard version == MocapArchiveFormat.version else { throw MocapArchiveReaderError.unsupportedVersion }

        let frames: RigFrames
        // MocapData validates the companion digest, frame counts, pose order and IDs.
        // Decode tracked poses once. Standalone archives retain the mapped random-access reader.
        if let companion, let byteCount = try Self.companionSize(companion)
        {
            let decoded = try RigMotionArchiveCodec.decode(data).archive
            guard byteCount <= RigMotionTracks.maximumByteCount(frameCount: decoded.count)
            else { throw MocapArchiveReaderError.invalidHeader("\(companion.lastPathComponent) exceeds the limit for this recording.") }
            let trackData = try Data(contentsOf: companion, options: .mappedIfSafe)
            let tracks = try RigMotionTracks.decode(trackData, poseData: data, poses: decoded)
            frames = .tracked(decoded, tracks)
            metadata = decoded.metadata
            frameCount = decoded.count
            failedFrameCount = decoded.failedFrameCount
        }
        else
        {
            let archive = try RigMotionArchiveReader(data)
            frames = .indexed(archive)
            metadata = archive.metadata
            frameCount = archive.count
            failedFrameCount = archive.failedFrameCount
        }
        rigFrames = frames
        if let faceFile, let size = try Self.companionSize(faceFile)
        {
            faceTrack = try MocapFaceTrack(file: faceFile, size: size, poses: data, metadata: metadata, count: frameCount) { frame in
                guard case let .available(people) = try frames.frame(frame).status else { return 0 }
                return people.count
            }
        }
        else { faceTrack = nil }
    }

    private static func companionSize(_ url: URL) throws -> Int?
    {
        do
        {
            let properties = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard properties.isRegularFile == true, let size = properties.fileSize
            else { throw MocapArchiveReaderError.invalidHeader("Expected a regular \(url.lastPathComponent) file.") }
            return size
        }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
        {
            return nil
        }
    }

    public func rigPeople(at frameIndex: Int) throws -> [MocapRigPerson]
    {
        guard (0 ..< frameCount).contains(frameIndex) else { throw MocapArchiveCodecError.invalidFrame("Frame index outside capture.") }
        guard case let .available(people) = try rigFrames.frame(frameIndex).status else { return [] }
        let face = faceTrack?.sample(frameIndex)
        return people.enumerated().map { index, person in
            MocapRigPerson(confidence: person.confidence, skinningTransforms: person.skinningTransforms,
                              translation: person.translation, faceWeights: index == face?.person ? face?.weights : nil)
        }
    }

    public func frameIndex(time: TimeInterval, loop: Bool) -> Int
    {
        Self.frameIndex(time: time, loop: loop, frameRate: Double(metadata.encodedFrameRate), frameCount: frameCount)
    }

    public static func frameIndex(time: TimeInterval, loop: Bool, frameRate: Double, frameCount: Int) -> Int
    {
        guard time.isFinite, frameRate.isFinite, frameRate > 0, frameCount > 0 else { return 0 }
        let duration = Double(frameCount) / frameRate
        let requestedFrame = (time * frameRate).rounded(.down)
        if loop
        {
            let phase = requestedFrame.isFinite
                ? requestedFrame.truncatingRemainder(dividingBy: Double(frameCount))
                : (time.truncatingRemainder(dividingBy: duration) * frameRate).rounded(.down)
            let wrapped = Int(phase) % frameCount
            return wrapped < 0 ? wrapped + frameCount : wrapped
        }
        return Int(min(max(requestedFrame, 0), Double(frameCount - 1)))
    }
}
