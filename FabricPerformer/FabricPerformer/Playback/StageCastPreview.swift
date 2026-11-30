import Foundation
import PerformerCore
import simd

struct CastRecording
{
    struct Key: Hashable
    {
        let url: URL
        let revision: UInt64
    }

    let url: URL
    let revision: UInt64
    let reader: MocapArchiveReader?
    var key: Key { Key(url: url, revision: revision) }
}

struct CastAssignmentRow: Identifiable
{
    let id: UUID
    let name: String
    let track: String
    let driven: Bool
    var trackID: UInt64? { UInt64(track.trimmingCharacters(in: .whitespacesAndNewlines)) }
}

struct CastPose: Identifiable
{
    struct Bone
    {
        let start: CGPoint
        let end: CGPoint
    }

    let id: UInt64
    let bones: [Bone]

    // Distance to the drawn limb, so adjacent or crossing silhouettes remain pickable.
    func distance(to point: CGPoint) -> CGFloat
    {
        bones.reduce(CGFloat.infinity) { nearest, bone in
            let dx = bone.end.x - bone.start.x, dy = bone.end.y - bone.start.y
            let x = point.x - bone.start.x, y = point.y - bone.start.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(1, max(0, (x * dx + y * dy) / lengthSquared)) : 0
            return min(nearest, hypot(x - t * dx, y - t * dy))
        }
    }
}

struct CastPreviewFrame
{
    let index: Int
    let count: Int
    let rate: Float
    let bounds: CGRect
    let poses: [CastPose]
}

/// Uses the same default skeleton, retargeting and capture projection as Stage playback.
/// Only open pickers request this geometry. Character meshes and the source movie are unnecessary.
struct CastPreviewRig: Sendable
{
    private let rig: MocapCharacterRig
    private let origins: [SIMD4<Float>]
    private let links: [(Int, Int)]

    init(model: CharacterModelImport)
    {
        rig = model.rig
        let joints = model.skeleton.joints
        origins = joints.map { $0.inverseBindTransform.inverse.columns.3 }
        let mapped = model.skeleton.coMotionJointMap.sourceIndices
        links = joints.indices.compactMap { index in
            guard mapped[index] >= 0 else { return nil }
            var parent = joints[index].parent
            while let p = parent, mapped[p] < 0 { parent = joints[p].parent }
            return parent.map { ($0, index) }
        }
    }

    func frame(_ archive: MocapArchiveReader, at index: Int) throws -> CastPreviewFrame
    {
        guard let tracks = archive.tracks else { throw PerformerResourceError.missingTracks }
        let people = try archive.rigPeople(at: index)
        return try project(zip(tracks.frames[index].map(\.id), people), size: archive.metadata.sourceSize,
                           index: index, count: archive.frameCount, rate: archive.metadata.encodedFrameRate)
    }

    func frame(_ live: MocapFramePayload) throws -> CastPreviewFrame
    {
        guard live.values["trackingVersion"] == [1], let size = live.sourceSize else { throw PerformerResourceError.missingTracks }
        let people = live.values.compactMap { key, entry -> (UInt64, MocapRigPerson)? in
            guard key.hasPrefix("track:"), let id = UInt64(key.dropFirst(6)) else { return nil }
            return (id, live.people[Int(entry[0])])
        }
        return try project(people, size: size, index: live.frameIndex, count: live.frameCount, rate: live.frameRate)
    }

    private func project(_ people: some Sequence<(UInt64, MocapRigPerson)>, size: SIMD2<Float>,
                         index: Int, count: Int, rate: Float) throws -> CastPreviewFrame
    {
        let focal = try CaptureCameraProjection(sourceSize: size).focalLength
        var bounds = CGRect(x: 0, y: 0, width: CGFloat(size.x), height: CGFloat(size.y))
        var poses: [CastPose] = []
        for (id, person) in people
        {
            let matrices = try rig.skinningMatrices(person.skinningTransforms)
            let points: [CGPoint?] = zip(matrices, origins).map { matrix, origin in
                let joint = matrix * origin
                let z = person.translation.z - joint.z
                guard z > 0.01 else { return nil }
                let x = size.x / 2 + focal * (person.translation.x + joint.x) / z
                let y = size.y / 2 + focal * (person.translation.y - joint.y) / z
                guard x.isFinite, y.isFinite else { return nil }
                return CGPoint(x: CGFloat(x), y: CGFloat(y))
            }
            let bones = links.compactMap { a, b -> CastPose.Bone? in
                guard let start = points[a], let end = points[b] else { return nil }
                bounds = bounds.union(CGRect(origin: start, size: .zero)).union(CGRect(origin: end, size: .zero))
                return CastPose.Bone(start: start, end: end)
            }
            poses.append(CastPose(id: id, bones: bones))
        }
        return CastPreviewFrame(index: index, count: count, rate: rate, bounds: bounds, poses: poses.sorted { $0.id < $1.id })
    }
}
