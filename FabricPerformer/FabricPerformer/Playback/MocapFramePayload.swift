import PerformerCore
import Foundation

/// A frame and its archive metadata, carried by Fabric's dictionary-of-float-arrays port.
struct MocapFramePayload
{
    typealias Values = [String: ContiguousArray<Float>]

    let frameIndex: Int
    let frameCount: Int
    let frameRate: Float
    let sourceSize: SIMD2<Float>?
    let bvh: CreatorBVHFrame?
    let people: [MocapRigPerson]
    let values: Values

    init(frameIndex: Int, archive: MocapArchiveReader) throws
    {
        self.frameIndex = frameIndex
        frameCount = archive.frameCount
        frameRate = archive.metadata.encodedFrameRate
        bvh = nil
        let size = archive.metadata.sourceSize
        sourceSize = size

        var fields: Values = [
            "frameIndex": [Float(frameIndex)],
            "frameCount": [Float(frameCount)],
            "frameRate": [frameRate],
            "sourceSize": [size.x, size.y],
        ]
        people = try archive.rigPeople(at: frameIndex)
        fields["formatVersion"] = [Float(MocapArchiveFormat.version)]
        for (index, person) in people.enumerated()
        {
            if let weights = person.faceWeights
            {
                fields["faceSample"] = [Float(index), weights.x, weights.y, weights.z]
            }
        }
        if let tracks = archive.tracks
        {
            fields["trackingVersion"] = [1]
            for (index, track) in tracks.frames[frameIndex].enumerated()
            {
                // Dictionary keys retain all 64 ID bits on Fabric's float-array port.
                fields["track:\(track.id)"] = [Float(index), track.matchedDetection ? 1 : 0]
            }
        }
        fields["confidence"] = ContiguousArray(people.map(\.confidence))
        fields["skinningTransforms"] = ContiguousArray(people.lazy.flatMap(\.skinningTransforms))
        fields["translations"] = ContiguousArray(people.lazy.flatMap { [$0.translation.x, $0.translation.y, $0.translation.z] })
        values = fields
    }

    init(values: Values) throws
    {
        if values["creatorBVHVersion"] != nil
        {
            guard values["faceSample"] == nil, values["trackingVersion"] == nil, let index = Self.scalar("frameIndex", in: values).flatMap(Int.init(exactly:)),
                  let count = Self.scalar("frameCount", in: values).flatMap(Int.init(exactly:)),
                  (1...240_000).contains(count), (0..<count).contains(index),
                  let rate = Self.scalar("frameRate", in: values), rate.isFinite, rate > 0
            else { throw PerformerResourceError.invalidMotionFrame }
            bvh = try CreatorBVHFrame(values: values)
            frameIndex = index
            frameCount = count
            frameRate = rate
            sourceSize = nil
            people = []
            self.values = values
            return
        }
        bvh = nil
        guard values["formatVersion"] == [Float(MocapArchiveFormat.version)],
              let index = Self.scalar("frameIndex", in: values).flatMap({ Int(exactly: $0) }),
              let count = Self.scalar("frameCount", in: values).flatMap({ Int(exactly: $0) }),
              count <= MocapArchiveFormat.maximumFrameCount, index >= 0, index < count,
              let rate = Self.scalar("frameRate", in: values),
              rate.isFinite, rate > 0, rate <= MocapArchiveFormat.maximumFrameRate,
              let dimensions = values["sourceSize"], dimensions.count == 2,
              dimensions.allSatisfy({ dimension in
                  guard let size = Int(exactly: dimension) else { return false }
                  return size > 0 && size <= MocapArchiveFormat.maximumDimension
              }),
              let confidence = values["confidence"],
              confidence.count <= MocapArchiveFormat.maximumPeoplePerFrame,
              confidence.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }),
              let skinningTransforms = values["skinningTransforms"],
              skinningTransforms.count == confidence.count * MocapRigPerson.skinningTransformCount,
              skinningTransforms.allSatisfy(\.isFinite),
              let translations = values["translations"],
              translations.count == confidence.count * 3,
              translations.allSatisfy(\.isFinite)
        else { throw PerformerResourceError.invalidMotionFrame }

        if let tracking = values["trackingVersion"]
        {
            guard tracking == [1] else { throw PerformerResourceError.invalidMotionFrame }
            var indices = Set<Int>()
            for (key, entry) in values where key.hasPrefix("track:")
            {
                guard let id = UInt64(key.dropFirst(6)), key == "track:\(id)", entry.count == 2,
                      let index = Int(exactly: entry[0]), confidence.indices.contains(index),
                      entry[1] == 0 || entry[1] == 1, indices.insert(index).inserted
                else { throw PerformerResourceError.invalidMotionFrame }
            }
            guard indices.count == confidence.count else { throw PerformerResourceError.invalidMotionFrame }
        }

        let face = try Self.faceSample(values)
        frameIndex = index
        frameCount = count
        frameRate = rate
        sourceSize = SIMD2(dimensions[0], dimensions[1])
        people = confidence.enumerated().map { personIndex, confidence in
            let translationOffset = personIndex * 3
            return MocapRigPerson(
                confidence: confidence,
                skinningTransforms: Self.personValues(skinningTransforms, count: MocapRigPerson.skinningTransformCount, index: personIndex),
                translation: SIMD3(translations[translationOffset], translations[translationOffset + 1], translations[translationOffset + 2]),
                faceWeights: personIndex == face?.person ? face?.weights : nil
            )
        }
        self.values = values
    }

    static func faceSample(_ values: Values) throws -> (person: Int, weights: SIMD3<Float>)?
    {
        guard let sample = values["faceSample"] else { return nil }
        guard values["formatVersion"] == [Float(MocapArchiveFormat.version)], values["creatorBVHVersion"] == nil,
              sample.count == 4, let person = Int(exactly: sample[0]),
              values["confidence"]?.indices.contains(person) == true,
              sample.dropFirst().allSatisfy({ (0...1).contains($0) })
        else { throw PerformerResourceError.invalidMotionFrame }
        return (person, SIMD3(sample[1], sample[2], sample[3]))
    }

    func people(forTrackID text: String) throws -> [MocapRigPerson]
    {
        guard let id = UInt64(text) else { throw PerformerResourceError.invalidTrackID }
        guard values["trackingVersion"] == [1] else
        {
            throw PerformerResourceError.missingTracks
        }
        guard let entry = values["track:\(id)"] else { return [] }
        return [people[Int(entry[0])]]
    }

    private static func scalar(_ name: String, in values: Values) -> Float?
    {
        guard let field = values[name], field.count == 1 else { return nil }
        return field[0]
    }

    private static func personValues(_ values: ContiguousArray<Float>, count: Int, index: Int) -> [Float]
    {
        let start = index * count
        return Array(values[start ..< start + count])
    }
}
