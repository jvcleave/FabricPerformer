import CryptoKit
import MocapData
import XCTest
@testable import PerformerCore

final class MocapArchiveReaderTests: XCTestCase
{
    func testCompactRigRecordsKeepRootAndCameraTranslationsSeparate() throws
    {
        let data = try makeCompactArchiveData(peopleCount: 1, capacity: 8)
        let reader = try MocapArchiveReader(data: data)
        XCTAssertEqual(reader.failedFrameCount, 1)
        XCTAssertTrue(try reader.rigPeople(at: 1).isEmpty)
        let detection = try XCTUnwrap(reader.rigPeople(at: 0).first)
        XCTAssertEqual(detection.confidence, 0.75)
        XCTAssertEqual(detection.translation, SIMD3(1, 2, 3))
        XCTAssertEqual(Array(detection.skinningTransforms.prefix(16)), [0,-1,0,4,1,0,0,5,0,0,1,6,0,0,0,1])
        XCTAssertEqual(Array(detection.skinningTransforms.suffix(16)), [0,-1,0,0,1,0,0,0,0,0,1,0,0,0,0,1])
        XCTAssertThrowsError(try reader.rigPeople(at: 2))
        for (offset, value) in [(176, Float(2)), (172 + 888, Float.nan)]
        {
            var invalid = data
            replaceUInt32(value.bitPattern, at: offset, in: &invalid)
            XCTAssertThrowsError(try MocapArchiveReader(data: invalid))
        }
        XCTAssertThrowsError(try MocapArchiveReader(data: data.dropLast()))
    }

    func testTrackedRecordingUsesTheCompanionPairedWithTheExactPoseFile() throws
    {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let poses = try makeCompactArchiveData(peopleCount: 2, capacity: 48)
        let file = directory.appending(path: "Duet Take 1-mocap.bin")
        try poses.write(to: file)
        XCTAssertNil(try MocapArchiveReader(archiveURL: file, includeTracks: true).tracks)

        let tracks = try RigMotionTracks(captureID: UUID(), frames: [
            [.init(id: UInt64.max, matchedDetection: false), .init(id: 9, matchedDetection: true)], [],
        ], poses: RigMotionArchiveCodec.decode(poses).archive)
        let sidecar = directory.appending(path: "Duet Take 1-tracks.bin")
        var encoded = try tracks.encode(poseData: poses)
        try encoded.write(to: sidecar)
        let reader = try MocapArchiveReader(archiveURL: file, includeTracks: true)
        XCTAssertEqual(reader.tracks, tracks)
        XCTAssertTrue(try reader.rigPeople(at: 1).isEmpty)
        XCTAssertEqual(try reader.rigPeople(at: 0).last?.translation.x, 2)

        for name in ["Other Take-mocap.bin", "Dance.BIN", "mocap.bin", "frames.bin"]
        {
            let other = directory.appending(path: name)
            try poses.write(to: other)
            XCTAssertNil(try MocapArchiveReader(archiveURL: other, includeTracks: true).tracks)
        }
        try encoded.write(to: directory.appending(path: "tracks.bin"))
        for name in ["frames.bin", "mocap.bin"]
        {
            XCTAssertEqual(try MocapArchiveReader(archiveURL: directory.appending(path: name), includeTracks: true).tracks, tracks)
        }
        let dance = directory.appending(path: "Dance.BIN")
        XCTAssertNil(try MocapArchiveReader(archiveURL: dance, includeTracks: true).tracks)
        try encoded.write(to: directory.appending(path: "Dance-tracks.bin"))
        XCTAssertEqual(try MocapArchiveReader(archiveURL: dance, includeTracks: true).tracks, tracks)

        encoded[24] ^= 1
        try encoded.write(to: sidecar)
        XCTAssertThrowsError(try MocapArchiveReader(archiveURL: file, includeTracks: true))
        XCTAssertNil(try MocapArchiveReader(archiveURL: file).tracks)
    }

    func testFaceCompanionBindsWeightsToTheRecordedPose() throws
    {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let poses = try makeCompactArchiveData(peopleCount: 2, capacity: 8)
        let file = directory.appending(path: "Expression-mocap.bin")
        try poses.write(to: file)
        let metadata = try MocapArchiveReader(data: poses).metadata
        let companion = directory.appending(path: "Expression-face-track.plist")
        let good: [String: Any] = [
            "version": 1, "captureID": metadata.videoSourceID.uuidString, "generation": metadata.encodedArtifactGeneration.uuidString,
            "archiveDigest": Data(SHA256.hash(data: poses)), "samples": Data([15, 204, 0, 102, 2, 0, 0, 0, 0, 0]),
            "trackedFrameCount": 1, "pairedFrameCount": 1,
        ]
        func load(_ fields: [String: Any]) throws -> MocapArchiveReader
        {
            try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0).write(to: companion)
            return try MocapArchiveReader(archiveURL: file, includeFace: true)
        }

        let archive = try load(good)
        let other = directory.appending(path: "Another Expression-mocap.bin")
        try poses.write(to: other)
        XCTAssertNil(try MocapArchiveReader(archiveURL: other, includeFace: true).rigPeople(at: 0)[1].faceWeights)
        let people = try archive.rigPeople(at: 0)
        XCTAssertNil(people[0].faceWeights)
        XCTAssertEqual(people[1].faceWeights, SIMD3<Float>(0.8, 0, 0.4))
        XCTAssertTrue(try archive.rigPeople(at: 1).isEmpty)
        let held = good.merging(["samples": Data([8, 204, 0, 102, 2, 0, 0, 0, 0, 0]),
                                 "trackedFrameCount": 0, "pairedFrameCount": 0]) { _, new in new }
        XCTAssertEqual(try load(held).rigPeople(at: 0)[1].faceWeights, people[1].faceWeights)

        for change: [String: Any] in [
            ["archiveDigest": Data(repeating: 0, count: 32)], ["generation": UUID().uuidString],
            ["samples": Data([15, 0, 0, 0, 3, 0, 0, 0, 0, 0])], ["samples": Data()],
            ["pairedFrameCount": 0], ["version": 2],
        ]
        {
            XCTAssertThrowsError(try load(good.merging(change) { _, new in new }))
        }
    }

    func testArchivePeopleCapacityDependsOnFormatAndHeader() throws
    {
        for capacity in [8, 48]
        {
            let data = try makeCompactArchiveData(peopleCount: capacity, capacity: UInt32(capacity))
            let reader = try MocapArchiveReader(data: data)
            let people = try reader.rigPeople(at: 0)
            XCTAssertEqual(people.count, capacity)
            XCTAssertEqual(people.last?.translation.x, Float(capacity))

            var overCapacity = data
            replaceUInt32(UInt32(capacity + 1), at: 160, in: &overCapacity)
            XCTAssertThrowsError(try MocapArchiveReader(data: overCapacity))
        }
    }

    func testResolvesLoopedAndClampedFrameIndexes() throws
    {
        let archiveReader = try MocapArchiveReader(data: makeCompactArchiveData(peopleCount: 1, capacity: 8))

        XCTAssertEqual(archiveReader.frameIndex(time: 0, loop: true), 0)
        XCTAssertEqual(archiveReader.frameIndex(time: 1.0 / 60.0, loop: true), 1)
        XCTAssertEqual(archiveReader.frameIndex(time: 2.0 / 60.0, loop: true), 0)
        XCTAssertEqual(archiveReader.frameIndex(time: -1.0 / 60.0, loop: true), 1)
        XCTAssertEqual(archiveReader.frameIndex(time: -1, loop: false), 0)
        XCTAssertEqual(archiveReader.frameIndex(time: 10, loop: false), 1)
        XCTAssertEqual(archiveReader.frameIndex(time: .greatestFiniteMagnitude, loop: false), 1)
        XCTAssertTrue((0 ..< archiveReader.frameCount).contains(archiveReader.frameIndex(time: .greatestFiniteMagnitude, loop: true)))
    }

    func testRejectsFullV2AndUnknownVersions() throws
    {
        for version: UInt32 in [2, 99]
        {
            var data = try makeCompactArchiveData(peopleCount: 1, capacity: 8)
            replaceUInt32(version, at: 4, in: &data)
            XCTAssertThrowsError(try MocapArchiveReader(data: data)) { error in
                XCTAssertEqual(error as? MocapArchiveReaderError, .unsupportedVersion)
            }
        }
    }

    func testIncludedCoupAerobicCapture() throws
    {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = repository.appending(path: "FabricScenes/Coup Aerobic/coup-aerobic-mocap.bin")
        let archive = try MocapArchiveReader(archiveURL: file)
        XCTAssertEqual(archive.frameCount, 730)
        XCTAssertEqual(archive.failedFrameCount, 0)
        for index in [0, archive.frameCount / 2, archive.frameCount - 1]
        {
            let person = try XCTUnwrap(archive.rigPeople(at: index).first)
            XCTAssertEqual(person.skinningTransforms.count, 24 * 16)
        }
    }

    private func makeCompactArchiveData(peopleCount: Int, capacity: UInt32) throws -> Data
    {
        let metadata = PerformerCore.MocapArchiveMetadata(
            videoSourceID: UUID(), encodedArtifactGeneration: UUID(), encodedWidth: 1920, encodedHeight: 1080,
            encodedFrameRate: 60, resizingMode: "scale", frameRateConversionMode: "source",
            modelCompatibilityVersion: 2, smplCompatibilityVersion: 1
        )
        let rotation: [Float] = [0, -1, 0, 1, 0, 0, 0, 0, 1]
        let rotations = Array(repeating: rotation, count: 24).flatMap { $0 }
        let people = try (0..<peopleCount).map { index in
            try RigMotionPerson(confidence: 0.75, values: rotations + [4, 5, 6, Float(index + 1), 2, 3])
        }
        let frames = [
            RigMotionFrame(videoFrameOrdinal: 0, sourceFrameIndex: 0, status: .available(people)),
            RigMotionFrame(videoFrameOrdinal: 1, sourceFrameIndex: 1, status: .failed(.prediction)),
        ]
        var data = try RigMotionArchiveCodec.encode(RigMotionArchive(metadata: metadata, frames: frames))
        replaceUInt32(capacity, at: 92, in: &data)
        return data
    }

    private func replaceUInt32(_ value: UInt32, at offset: Int, in data: inout Data)
    {
        var littleEndianValue = value.littleEndian
        withUnsafeBytes(of: &littleEndianValue)
        { bytes in
            data.replaceSubrange(offset ..< offset + 4, with: bytes)
        }
    }
}
