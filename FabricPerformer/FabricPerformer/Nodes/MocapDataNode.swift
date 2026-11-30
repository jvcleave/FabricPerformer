import PerformerCore
import Fabric
import Foundation
import Metal
import Satin
import SwiftUI
import os

public final class MocapDataNode: Node
{
    public override class var name: String { "Motion Data" }
    public override class var nodeType: Node.NodeType { .Utility }
    public override class var nodeExecutionMode: Node.ExecutionMode { .Provider }
    public override class var nodeTimeMode: Node.TimeMode { .TimeBase }
    public override class var nodeDescription: String { "Play a CoMotion recording or a Creator BVH take as shared motion frames." }

    private struct SourceRequest: Equatable, Sendable
    {
        var settings: MocapDataSettings
        var revision: UInt64 = 0
    }

    // The editor updates the request. The graph owns the loaded archive and frame.
    private let sourceRequest: OSAllocatedUnfairLock<SourceRequest>
    private var attemptedSource: SourceRequest?
    private var pendingArchive: PerformerAssetLoad<MotionRecording>?
    private var archive: MotionRecording?
    private var lastFrameIndex: Int?

    private let analysis = OSAllocatedUnfairLock(initialState: MotionAnalysisState())
    private static let trackLogger = Logger(subsystem: "com.jvclabs.FabricPerformer", category: "Motion Data")

    // Settings can scrub the immutable recording independently of graph playback.
    private let previewArchive = OSAllocatedUnfairLock(initialState: Optional<(SourceRequest, MocapArchiveReader)>.none)

    func castRecording() -> CastRecording?
    {
        let request = sourceRequest.withLock { $0 }
        let settings = request.settings.resolvingArchive(relativeTo: graph?.fileReferenceBaseURL)
        guard let url = settings.motionArchiveURL else { return nil }
        let resolved = SourceRequest(settings: settings, revision: request.revision)
        let reader = previewArchive.withLock { $0?.0 == resolved ? $0?.1 : nil }
        return CastRecording(url: url, revision: request.revision, reader: reader)
    }

    private var outputMocapFrame: NodePort<MocapFramePayload.Values> { port(named: "outputMocapFrame") }
    private var outputSourceSize: NodePort<SIMD2<Float>> { port(named: "outputSourceSize") }

    public override func deriveSubtitle() -> String?
    {
        sourceRequest.withLock { $0.settings.motionArchiveURL?.lastPathComponent }
    }

    public override var settings: (any NodeSettings)?
    {
        sourceRequest.withLock { $0.settings }.savingArchive(relativeTo: graph?.fileReferenceBaseURL)
    }

    public override class func registerPorts(context: Context) -> [(name: String, port: Fabric.Port)]
    {
        super.registerPorts(context: context) + MocapPlaybackPorts.timingInputs() + [
            (
                "outputMocapFrame",
                NodePort<MocapFramePayload.Values>(
                    name: "Motion Frame",
                    kind: .Outlet,
                    description: "CoMotion detections or a Creator BVH joint pose for the selected frame"
                )
            ),
            (
                "outputSourceSize",
                NodePort<SIMD2<Float>>(
                    name: "Source Size",
                    kind: .Outlet,
                    description: "Encoded source width and height"
                )
            ),
        ]
    }

    public required init(context: Context)
    {
        sourceRequest = OSAllocatedUnfairLock(initialState: SourceRequest(settings: .init()))
        super.init(context: context)
    }

    public required init(from decoder: Decoder) throws
    {
        let settings = try MocapDataSettings(from: decoder)
        sourceRequest = OSAllocatedUnfairLock(initialState: SourceRequest(settings: settings))
        try super.init(from: decoder)
    }

    public override func apply(_ settings: any NodeSettings)
    {
        guard let settings = settings as? MocapDataSettings else { return }
        let directory = graph?.fileReferenceBaseURL
        let archiveURL = settings.resolvingArchive(relativeTo: directory).motionArchiveURL
        sourceRequest.withLock { request in
            if request.settings.resolvingArchive(relativeTo: directory).motionArchiveURL != archiveURL
            {
                request.revision &+= 1
            }
            request.settings = settings
        }
    }

    public override func providesSettingsView() -> Bool { true }
    public override var settingsSize: SettingsViewSize { .Large }

    public override func settingsView() -> AnyView
    {
        performOnMainSync
        {
            let settings = sourceRequest.withLock { $0.settings }
            let section = MotionArchiveSettingsSection(
                acceptsBVH: true,
                archiveURL: settings.resolvingArchive(relativeTo: graph?.fileReferenceBaseURL).motionArchiveURL,
                storesAbsolutePath: settings.storeAbsoluteArchivePath == true,
                selectArchive: { [weak self] url in
                    guard let self else { return }
                    let directory = self.graph?.fileReferenceBaseURL
                    var settings = self.sourceRequest.withLock { request in
                        if request.settings.resolvingArchive(relativeTo: directory).motionArchiveURL == url
                        {
                            request.revision &+= 1
                        }
                        return request.settings
                    }
                    settings.motionArchiveURL = url
                    self.setSettings(settings.savingArchive(relativeTo: directory))
                },
                setPathStorage: { [weak self] enabled in
                    guard let self else { return }
                    var settings = self.sourceRequest.withLock { $0.settings }
                    settings.storeAbsoluteArchivePath = enabled ? true : nil
                    self.setSettings(settings.savingArchive(relativeTo: self.graph?.fileReferenceBaseURL))
                }
            )
            return AnyView(MotionDataSettingsView(
                archiveSection: section,
                analysis: { [weak self] in self?.analysis.withLock { $0 } ?? MotionAnalysisState() },
                setLogging: { [weak self] enabled in self?.analysis.withLock { $0.logsTracks = enabled } }
            ))
        }
    }

    public override func stopExecution(renderer: GraphRenderer) throws
    {
        attemptedSource = nil
        clearArchive()
        try super.stopExecution(renderer: renderer)
    }

    public override func execute(
        renderer: GraphRenderer,
        executionInfo: GraphExecutionInfo,
        renderPassDescriptor: MTLRenderPassDescriptor,
        commandBuffer: MTLCommandBuffer
    ) throws
    {
        let selection = sourceRequest.withLock { $0 }
        let request = SourceRequest(
            settings: selection.settings.resolvingArchive(relativeTo: graph?.fileReferenceBaseURL),
            revision: selection.revision
        )
        do
        {
            if attemptedSource != request
            {
                attemptedSource = request
                clearArchive()
                if let url = request.settings.motionArchiveURL
                {
                    pendingArchive = PerformerAssetLoad { try MotionRecording(url: url) }
                }
            }
            if let ready = pendingArchive?.poll(forExport: executionInfo.isExporting)
            {
                pendingArchive = nil
                guard sourceRequest.withLock({ $0.revision == request.revision }) else { return }
                let loaded = try ready.get()
                archive = loaded
                if case let .archive(reader) = loaded { previewArchive.withLock { $0 = (request, reader) } }
                outputSourceSize.send(loaded.sourceSize)
            }

            guard let archive, let url = request.settings.motionArchiveURL else { return }
            let index = MocapFrameSelection.resolveFrameIndex(node: self, graphTime: executionInfo.timing.time, sample: archive.frameIndex)
            guard lastFrameIndex != index else { return }
            lastFrameIndex = index
            let values = try archive.values(frameIndex: index)
            guard sourceRequest.withLock({ $0.revision == request.revision }) else { return }
            let frame = MotionFrameAnalysis(source: url, index: index, recording: archive, values: values)
            let previous = analysis.withLock { state in
                let previous = state.logsTracks ? state.frame : nil
                state.frame = frame
                state.error = nil
                return previous
            }
            if let previous, let message = frame.logChanges(since: previous)
            {
                Self.trackLogger.notice("\(message, privacy: .public)")
            }
            outputMocapFrame.send(values)
        }
        catch
        {
            outputMocapFrame.send(nil)
            guard sourceRequest.withLock({ $0.revision == request.revision }) else { return }
            analysis.withLock {
                $0.frame = nil
                $0.error = error.localizedDescription
            }
            throw FabricError(.execution(.failed), severity: .recoverable, message: error.localizedDescription, underlyingError: error)
        }
    }

    private func clearArchive()
    {
        previewArchive.withLock { $0 = nil }
        analysis.withLock {
            $0.frame = nil
            $0.error = nil
        }
        pendingArchive = nil
        archive = nil
        lastFrameIndex = nil
        outputMocapFrame.send(nil)
        outputSourceSize.send(nil)
    }
}
