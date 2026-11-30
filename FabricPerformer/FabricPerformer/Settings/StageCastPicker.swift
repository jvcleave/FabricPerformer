import PerformerCore
import SwiftUI

struct StageCastPicker: View
{
    let assignment: UUID
    let rows: @MainActor () -> [CastAssignmentRow]
    let recording: @MainActor () -> CastRecording?
    let liveFrame: () -> MocapFramePayload?
    let assign: @MainActor (String, UUID) -> Void
    let done: () -> Void

    var body: some View
    {
        TimelineView(.periodic(from: .now, by: 0.12)) { _ in
            let source = recording()
            let cast = rows()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button("Back to Cast", systemImage: "chevron.left", action: done)
                    Spacer()
                    if let row = cast.first(where: { $0.id == assignment }) {
                        Text(row.name).font(.headline)
                        if !row.track.isEmpty && !row.driven {
                            Button("Clear Assignment") { assign("", assignment) }
                        }
                    }
                }
                CastRecordingView(source: source, live: liveFrame(), cast: cast, assignment: assignment) { id in
                    // The graph can be rewired, edited or switched between display and click.
                    let current = rows()
                    guard recording()?.key == source?.key, let row = current.first(where: { $0.id == assignment }),
                          !row.driven, !current.contains(where: { $0.id != assignment && $0.trackID == id }) else { return }
                    assign(String(id), assignment)
                }
                .id(source?.key)
            }.padding(.horizontal, 6)
        }
    }
}

private struct CastRecordingView: View
{
    let source: CastRecording?
    let live: MocapFramePayload?
    let cast: [CastAssignmentRow]
    let assignment: UUID
    let pick: (UInt64) -> Void

    @State private var rig: CastPreviewRig?
    @State private var archive: MocapArchiveReader?
    @State private var loadError: String?
    @State private var scrubbed: Int?
    private let noTracks = "This recording has no persistent tracks. Choose Use Default Character on the Stage to play it."

    private var liveOnly: Bool { source == nil }

    var body: some View
    {
        Group {
            if source?.url.pathExtension.lowercased() == "bvh" || (liveOnly && live != nil && live?.values["trackingVersion"] == nil) {
                message(noTracks)
            } else if liveOnly && live == nil {
                message("Connect Motion Data and choose a recording to see its performers.")
            } else if let loadError { message(loadError) }
            else if let archive, archive.tracks == nil { message(noTracks) }
            else if let rig {
                if let archive {
                    let index = min(max(0, scrubbed ?? live?.frameIndex ?? 0), archive.frameCount - 1)
                    preview(Result { try rig.frame(archive, at: index) }, canScrub: true)
                } else if let live {
                    preview(Result { try rig.frame(live) }, canScrub: false)
                } else { message("Connect Motion Data and choose a recording to see its performers.") }
            } else { ProgressView("Loading capture preview…").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: liveOnly && live?.values["trackingVersion"] == nil) {
            guard source?.url.pathExtension.lowercased() != "bvh",
                  !liveOnly || live?.values["trackingVersion"] != nil else { return }
            do {
                let result = try await Task.detached(priority: .userInitiated) { [source] in
                    var reader = source?.reader
                    if reader == nil, let url = source?.url {
                        reader = try PerformerResources.motionArchive(url, includeTracks: true)
                    }
                    let needsRig = reader == nil || reader?.tracks != nil
                    let rig = needsRig ? try await CastPreviewRig(model: PerformerResources.defaultHumanModel()) : nil
                    return (rig, reader)
                }.value
                try Task.checkCancellation()
                (rig, archive) = result
            } catch {
                if !Task.isCancelled { loadError = error.localizedDescription }
            }
        }
    }

    private func message(_ text: String) -> some View
    {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func preview(_ result: Result<CastPreviewFrame, Error>, canScrub: Bool) -> some View
    {
        switch result {
        case let .failure(error): message(error.localizedDescription)
        case let .success(frame):
            VStack(alignment: .leading, spacing: 8) {
                CastPoseCanvas(frame: frame, cast: cast, assignment: assignment, pick: pick)
                HStack {
                    Text(String(format: "%.2f s", Double(frame.index) / Double(frame.rate))).monospacedDigit()
                    if canScrub && frame.count > 1 {
                        Slider(value: Binding(get: { Double(frame.index) }, set: { scrubbed = Int($0.rounded()) }),
                               in: 0...Double(frame.count - 1)).accessibilityLabel("Preview time")
                        if live != nil {
                            Button(scrubbed == nil ? "Freeze Frame" : "Follow Playback") {
                                scrubbed = scrubbed == nil ? frame.index : nil
                            }
                        }
                    }
                }
                HStack {
                    Text(frame.poses.isEmpty ? "No performers in this frame." : "Click a pose to assign it.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("Visible performers") {
                        ForEach(frame.poses) { pose in
                            let owner = cast.first { $0.trackID == pose.id }
                            Button(owner.map { "\($0.name) (track \(pose.id))" } ?? "Track \(pose.id)") { pick(pose.id) }
                                .disabled(owner != nil && owner?.id != assignment)
                        }
                    }.fixedSize().disabled(frame.poses.isEmpty)
                }
            }
        }
    }
}

private struct CastPoseCanvas: View
{
    let frame: CastPreviewFrame
    let cast: [CastAssignmentRow]
    let assignment: UUID
    let pick: (UInt64) -> Void

    var body: some View
    {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = max(0.001, min((size.width - 24) / frame.bounds.width, (size.height - 28) / frame.bounds.height))
            let offset = CGPoint(x: size.width / 2 - frame.bounds.midX * scale, y: size.height / 2 - frame.bounds.midY * scale)
            Canvas { context, _ in
                for pose in frame.poses {
                    let owner = cast.first { $0.trackID == pose.id }
                    let color: Color = owner?.id == assignment ? .yellow : owner != nil ? .cyan : .white
                    var path = Path()
                    for bone in pose.bones {
                        path.move(to: screen(bone.start, scale: scale, offset: offset))
                        path.addLine(to: screen(bone.end, scale: scale, offset: offset))
                    }
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    if let top = pose.bones.flatMap({ [$0.start, $0.end] }).min(by: { $0.y < $1.y }) {
                        let label = Text(owner?.name ?? "#\(pose.id)").font(.caption.bold()).foregroundStyle(color)
                        context.draw(label, at: screen(top, scale: scale, offset: offset), anchor: .bottom)
                    }
                }
            }
            .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 6))
            .overlay { CastPoseHitArea { point in
                let local = CGPoint(x: (point.x - offset.x) / scale, y: (point.y - offset.y) / scale)
                let nearest = frame.poses.map { ($0.id, $0.distance(to: local)) }.min { $0.1 < $1.1 }
                if let nearest, nearest.1 * scale <= 14 { pick(nearest.0) }
            } }
            .accessibilityLabel("Tracked performer poses")
        }
    }

    private func screen(_ p: CGPoint, scale: CGFloat, offset: CGPoint) -> CGPoint
    {
        CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y)
    }
}

/// Pick the pose under the initial press, even if the next playback frame arrives before release.
private struct CastPoseHitArea: NSViewRepresentable
{
    let pick: (CGPoint) -> Void

    final class HitView: NSView
    {
        var pick: ((CGPoint) -> Void)?
        override var isFlipped: Bool { true }

        override func mouseDown(with event: NSEvent)
        {
            pick?(convert(event.locationInWindow, from: nil))
        }
    }

    func makeNSView(context: Context) -> HitView { HitView() }
    func updateNSView(_ view: HitView, context: Context) { view.pick = pick }
}
