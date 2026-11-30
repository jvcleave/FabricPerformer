import Foundation
import MocapData

/// Retains only the small diagnostic fields of the frame sent by Motion Data.
struct MotionFrameAnalysis
{
    let source: URL
    let index: Int
    private let count: Int
    private let rate: Double
    private let confidence: ContiguousArray<Float>
    private let tracks: [RigMotionTrack]?
    private let jointCount: Int?

    init(source: URL, index: Int, recording: MotionRecording, values: MocapFramePayload.Values)
    {
        self.source = source
        self.index = index
        switch recording
        {
            case let .archive(archive):
                count = archive.frameCount
                rate = Double(archive.metadata.encodedFrameRate)
                confidence = values["confidence"] ?? []
                tracks = archive.tracks?.frames[index]
                jointCount = nil
            case let .bvh(motion, _):
                count = motion.frameCount
                rate = motion.frameRate
                confidence = []
                tracks = nil
                jointCount = motion.layout.count
        }
    }

    var hasTracks: Bool { tracks != nil }

    private var position: String
    {
        "Frame index \(index) · \(String(format: "%.3f", Double(index) / rate)) s"
    }

    private var sourceName: String
    {
        source.lastPathComponent == "frames.bin"
            ? source.deletingLastPathComponent().lastPathComponent + "/frames.bin"
            : source.lastPathComponent
    }

    var summary: String
    {
        let fps = rate.formatted(.number.precision(.fractionLength(0...3)))
        var lines = [sourceName, position, "\(count) frames · \(fps) fps"]

        if let jointCount
        {
            lines.append("Creator BVH · \(jointCount) posed joints")
        }
        else
        {
            lines.append("People in frame: \(confidence.count)")
            if let tracks
            {
                for (index, track) in tracks.enumerated()
                {
                    let match = track.matchedDetection ? "matched" : "unmatched"
                    lines.append("Track \(track.id) · \(match) · confidence \(confidence[index])")
                }
            }
            else
            {
                lines.append("Per-frame detections only")
                for (index, value) in confidence.enumerated()
                {
                    lines.append("Detection \(index + 1) · confidence \(value)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Only neighboring samples establish a transition. Seeking starts a new comparison.
    func logChanges(since previous: Self) -> String?
    {
        guard source == previous.source, abs(index - previous.index) == 1,
              let tracks, let previousTracks = previous.tracks, tracks != previousTracks else { return nil }
        let before = Dictionary(uniqueKeysWithValues: previousTracks.map { ($0.id, $0.matchedDetection) })
        let after = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0.matchedDetection) })
        let changes = Set(before.keys).union(after.keys).sorted().compactMap { id -> String? in
            switch (before[id], after[id])
            {
                case (nil, let matched?): return "Track \(id) appeared (\(matched ? "matched" : "unmatched"))"
                case (.some, nil): return "Track \(id) disappeared"
                case (true, false): return "Track \(id) lost detection match"
                case (false, true): return "Track \(id) regained detection match"
                default: return nil
            }
        }
        guard !changes.isEmpty else { return nil }
        return "\(sourceName) · \(position) · " + changes.joined(separator: ", ")
    }
}

struct MotionAnalysisState
{
    var frame: MotionFrameAnalysis?
    var error: String?
    var logsTracks = false
}
