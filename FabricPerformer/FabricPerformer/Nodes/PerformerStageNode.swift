import PerformerCore
import Fabric
import Foundation
import Metal
import Satin
import SwiftUI
import os
import simd

public final class PerformerStageNode: ObjectNode<Object>
{
    public override class var name: String { "Performer Stage" }
    public override class var nodeType: Node.NodeType { .Object(objectType: .Mesh) }
    public override class var nodeDescription: String { "Cast performers by track and frame the scene with one source camera." }

    private struct Assignment
    {
        let character: NodePort<PortValue>
        let track: ParameterPort<String>
    }

    private struct Configuration
    {
        var value = PerformerStageSettings()
        var revision: UInt64 = 0
        var assignments: [Assignment] = []
    }

    private static let useDefault = "Use Default Performer"
    private static let previousUseDefault = "Use Default Character"

    private lazy var captureSpace = Object(context: context, label: "Performer Capture Space")
    private lazy var sceneObject: Object = {
        let root = Object(context: context, label: Self.name)
        root.add(captureSpace)
        return root
    }()

    // The editor publishes a selection. The graph applies completed camera imports.
    private let configuration = OSAllocatedUnfairLock(initialState: Configuration())
    private var attemptedCameraURL: URL?
    private var attemptedCameraRevision: UInt64?
    private var pendingCamera: PerformerAssetLoad<StageSourceCamera>?
    private var sourceCamera: StageSourceCamera?

    private var characterDirectory: URL?
    private var characters: [UUID: StageCharacter] = [:]
    private var lastTracks: [String] = []
    private var usedDefault = false
    private let previewFrame = OSAllocatedUnfairLock(initialState: Optional<MocapFramePayload>.none)
    private var motionFrame: MocapFramePayload?
    private var didReadMotionFrame = false
    private var lastSelection: MocapFrameSelection?
    private var boundingBox: Mesh?

    public override var object: Object? { sceneObject }

    public required init(context: Context)
    {
        super.init(context: context)
        configure(PerformerStageSettings())
    }

    init(context: Context, settings: PerformerStageSettings)
    {
        super.init(context: context)
        configure(settings)
    }

    public required init(from decoder: Decoder) throws
    {
        let saved = try PerformerStageSettings(from: decoder)
        try super.init(from: decoder)
        let policy: ParameterPort<String> = port(named: "inputUnassignedTracks")
        if policy.value == Self.previousUseDefault { policy.value = Self.useDefault }
        configure(saved)
    }

    public override var settings: (any NodeSettings)?
    {
        configuration.withLock { $0.value }.forSaving(relativeTo: graph?.fileReferenceBaseURL)
    }

    public override func apply(_ settings: any NodeSettings)
    {
        guard let saved = settings as? PerformerStageSettings else { return }
        configure(saved)
        super.apply(settings)
    }

    private func configure(_ settings: PerformerStageSettings)
    {
        var saved = settings
        saved.performerCount = min(max(0, saved.performerCount), PerformerStageSettings.maximumPerformers)
        var assignments = configuration.withLock { $0.assignments }
        while assignments.count > saved.performerCount
        {
            let last = assignments.removeLast()
            for port: Fabric.Port in [last.character, last.track]
            {
                graph?.disconnectAll(from: port)
                removePort(port)
            }
        }
        while assignments.count < saved.performerCount
        {
            let number = assignments.count + 1
            let character = NodePort<PortValue>(name: "Performer \(number)", kind: .Inlet, description: "Model for performer \(number)")
            let track = ParameterPort(parameter: StringParameter("Track ID \(number)", "", .inputfield, "Decimal CoMotion track ID"))
            addDynamicPort(character, name: "inputCharacter\(number)")
            addDynamicPort(track, name: "inputTrackID\(number)")
            assignments.append(Assignment(character: character, track: track))
        }
        let castPorts: [Fabric.Port] = assignments.flatMap { [$0.character, $0.track] }
        let ids = Set(castPorts.map(\.id))
        reorderPorts(castPorts + ports.filter { !ids.contains($0.id) })
        configuration.withLock { [saved, assignments] state in
            if state.value.sourceCameraUSDZ != saved.sourceCameraUSDZ { state.revision &+= 1 }
            state.value = saved
            state.assignments = assignments
        }
        markDirty()
    }

    public override func providesSettingsView() -> Bool { true }
    public override var settingsSize: SettingsViewSize { .Custom(size: CGSize(width: 560, height: 470)) }

    @MainActor private func castRows() -> [CastAssignmentRow]
    {
        configuration.withLock { $0.assignments }.enumerated().map { index, assignment in
            var source = assignment.character.connectedOutlets.first?.node
            var visited = Set<UUID>()
            while let inspector = source as? CharacterInspectorNode, visited.insert(inspector.id).inserted
            {
                source = inspector.inputCharacter.connectedOutlets.first?.node
            }
            let character = (source as? PerformerNode)?.settings as? CharacterModelSettings
            let assetName = character.map { $0.characterModelURL?.deletingPathExtension().lastPathComponent ?? "Default Human" }
            let label = source?.subtitle ?? assetName ?? source?.title ?? "Performer \(index + 1)"
            return CastAssignmentRow(id: assignment.track.id, name: label, track: assignment.track.value ?? "",
                                     driven: !assignment.track.connectedOutlets.isEmpty)
        }
    }

    @MainActor private func castRecording() -> CastRecording?
    {
        let motion: NodePort<MocapFramePayload.Values> = port(named: "inputMocapFrame")
        var source = motion.connectedOutlets.first?.node
        var visited = Set<UUID>()
        while let controls = source as? FaceControlsNode, visited.insert(controls.id).inserted
        {
            let input: NodePort<MocapFramePayload.Values> = controls.port(named: "inputMotionFrame")
            source = input.connectedOutlets.first?.node
        }
        return (source as? MocapDataNode)?.castRecording()
    }

    @MainActor private func setCastTrack(_ track: String, for id: UUID)
    {
        let assignments = configuration.withLock { $0.assignments }
        guard let slot = assignments.first(where: { $0.track.id == id }), slot.track.connectedOutlets.isEmpty,
              let parameter = slot.track.parameter as? StringParameter, parameter.value != track else { return }
        let previous = parameter.value
        graph?.undoManager?.registerUndo(withTarget: self) { stage in
            stage.setCastTrack(previous, for: id)
        }
        graph?.undoManager?.setActionName("Assign Performer")
        parameter.value = track
        markDirty()
    }

    public override func settingsView() -> AnyView
    {
        performOnMainSync {
            let directory = graph?.fileReferenceBaseURL
            let saved = configuration.withLock { $0.value }
            return AnyView(PerformerStageSettingsView(
                castRows: { [weak self] in self?.castRows() ?? [] },
                castRecording: { [weak self] in self?.castRecording() },
                liveFrame: { [weak self] in self?.previewFrame.withLock { $0 } },
                setTrack: { [weak self] track, id in self?.setCastTrack(track, for: id) },
                performerCount: saved.performerCount,
                setPerformerCount: { [weak self] count in
                    guard let self else { return }
                    var saved = configuration.withLock { $0.value }
                    saved.performerCount = count
                    setSettings(saved)
                },
                cameraURL: saved.resolvedURL(relativeTo: directory),
                storesAbsolutePath: saved.storeAbsoluteCameraPath == true,
                selectCamera: { [weak self] url in
                    guard let self else { return }
                    var saved = configuration.withLock { $0.value }
                    saved.sourceCameraUSDZ = url
                    setSettings(saved.forSaving(relativeTo: graph?.fileReferenceBaseURL))
                },
                setPathStorage: { [weak self] absolute in
                    guard let self else { return }
                    var saved = configuration.withLock { $0.value }
                    saved.sourceCameraUSDZ = saved.resolvedURL(relativeTo: graph?.fileReferenceBaseURL)
                    saved.storeAbsoluteCameraPath = absolute
                    setSettings(saved.forSaving(relativeTo: graph?.fileReferenceBaseURL))
                }
            ))
        }
    }

    public override class func registerPorts(context: Context) -> [(name: String, port: Fabric.Port)]
    {
        let objectPorts = super.registerPorts(context: context)
        for (name, port) in objectPorts where name == "inputOrientation"
        {
            (port.parameter as? Float4Parameter)?.value = PerformerStageCameraNode.defaultOrientation
        }
        return [
            (
                "inputUnassignedTracks",
                ParameterPort(parameter: StringParameter("Unassigned Tracks", "Ignore", ["Ignore", useDefault], .dropdown,
                                                         "Choose how to draw people without a track assignment"))
            ),
            (
                "inputDefaultCharacter",
                NodePort<PortValue>(name: "Default Performer", kind: .Inlet, description: "Performer for unassigned tracks or a BVH take")
            ),
            (
                "inputMocapFrame",
                NodePort<MocapFramePayload.Values>(
                    name: "Motion Frame", kind: .Inlet, description: "Detections and pose parameters from Motion Data"
                )
            ),
            (
                "inputCameraDistance",
                ParameterPort(parameter: FloatParameter(
                    "Camera Distance", 0, .inputfield, "Distance from the capture eye to the view pivot in scene units"
                ))
            ),
            (
                "inputDrawBoundingBox",
                ParameterPort(parameter: BoolParameter(
                    "Draw Bounding Box", false, .toggle, "Draw the bounds of the visible posed performer"
                ))
            ),
            (
                "outputCameraLens",
                NodePort<[String: Float]>(
                    name: "Camera Lens", kind: .Outlet, description: "Authored CoMotion lens or full-clip and follow bounds for BVH framing"
                )
            ),
            (
                "outputCameraTransform",
                NodePort<simd_float4x4>(
                    name: "Camera Transform", kind: .Outlet, description: "World transform of the capture eye"
                )
            ),
        ] + MocapPlaybackPorts.selectionInputs(maximumBodies: PerformerStageSettings.maximumPerformers) + objectPorts
    }

    public override func stopExecution(renderer: GraphRenderer) throws
    {
        pendingCamera = nil
        attemptedCameraURL = nil
        attemptedCameraRevision = nil
        sourceCamera = nil
        captureSpace.removeAll()
        characterDirectory = nil
        characters.removeAll()
        lastTracks.removeAll()
        usedDefault = false
        previewFrame.withLock { $0 = nil }
        motionFrame = nil
        didReadMotionFrame = false
        lastSelection = nil
        boundingBox = nil
        try super.stopExecution(renderer: renderer)
    }

    public override func execute(
        renderer: GraphRenderer,
        executionInfo: GraphExecutionInfo,
        renderPassDescriptor: MTLRenderPassDescriptor,
        commandBuffer: MTLCommandBuffer
    ) throws
    {
        let distancePort: ParameterPort<Float> = port(named: "inputCameraDistance")
        let distance = distancePort.value ?? 0
        let position = inputPosition.value ?? .zero
        let scale = inputScale.value ?? .one
        let orientationLength = simd_length_squared(inputOrientation.value ?? PerformerStageCameraNode.defaultOrientation)
        guard distance.isFinite, distance >= 0, position.x.isFinite, position.y.isFinite, position.z.isFinite,
              scale.x.isFinite, scale.y.isFinite, scale.z.isFinite, scale.x > 0, scale.y > 0, scale.z > 0,
              orientationLength.isFinite, orientationLength > 0
        else
        {
            throw FabricError(
                .execution(.failed),
                severity: .recoverable,
                message: "Performer Stage requires a finite position, valid orientation, positive scale, and nonnegative camera distance."
            )
        }
        _ = evaluate(object: sceneObject, atTime: executionInfo.timing.time)
        let request = configuration.withLock { $0 }
        let url = request.value.resolvedURL(relativeTo: graph?.fileReferenceBaseURL)
        var cameraError: Error?
        let cameraChanged = url != attemptedCameraURL || request.revision != attemptedCameraRevision
        if cameraChanged
        {
            attemptedCameraURL = url
            attemptedCameraRevision = request.revision
            sourceCamera = nil
            pendingCamera = url.map { url in PerformerAssetLoad { try await StageSourceCamera(url: url) } }
        }
        if let ready = pendingCamera?.poll(forExport: executionInfo.isExporting)
        {
            pendingCamera = nil
            guard configuration.withLock({ $0.revision == request.revision }) else { return }
            do { sourceCamera = try ready.get() }
            catch { cameraError = error }
        }
        let lens: NodePort<[String: Float]> = port(named: "outputCameraLens")
        let cameraTransform: NodePort<simd_float4x4> = port(named: "outputCameraTransform")
        let policy: ParameterPort<String> = port(named: "inputUnassignedTracks")
        let useDefault = policy.value == Self.useDefault || policy.value == Self.previousUseDefault
        let defaultPort: NodePort<PortValue> = port(named: "inputDefaultCharacter")
        let assignments = request.assignments
        let inputs = assignments.map(\.character) + (useDefault ? [defaultPort] : [])
        let loadError = updateCharacters(inputs, forExport: executionInfo.isExporting)
        let defaultModel = characters[defaultPort.id]?.renderable
        var castError: Error?
        defer { updateBoundingBox() }
        do
        {
            try updateMotionFrame()
            let bvh = motionFrame?.bvh
            var placement = matrix_identity_float4x4
            if bvh == nil
            {
                placement = sourceCamera?.captureToStage ?? matrix_identity_float4x4
                placement.columns.3.z += distance
            }
            if captureSpace.localMatrix != placement { captureSpace.localMatrix = placement }
            cameraTransform.send(captureSpace.worldMatrix)
            if let bvh, let defaultModel
            {
                let binding = try defaultModel.binding(bvh)
                let anchor = bvh.sample.anchor
                var tracked = binding.tracked
                tracked.min += anchor
                tracked.max += anchor
                lens.send(StageMotionFraming(travel: transformBounds(binding.travel, captureSpace.worldMatrix),
                                             tracked: transformBounds(tracked, captureSpace.worldMatrix)).values)
            }
            else
            {
                lens.send(bvh == nil ? sourceCamera?.lens : nil)
            }
            if let motionFrame
            {
                let selection = MocapFrameSelection(node: self, frameIndex: motionFrame.frameIndex)
                let tracks = assignments.map { $0.track.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
                if lastSelection != selection || tracks != lastTracks || usedDefault != useDefault
                {
                    castError = try poseCast(frame: motionFrame, selection: selection, assignments: assignments,
                                 tracks: tracks, defaultPort: defaultPort)
                    lastSelection = selection
                    lastTracks = tracks
                    usedDefault = useDefault
                }
                for character in characters.values { try character.renderable?.encode(commandBuffer: commandBuffer) }
            }
        }
        catch
        {
            lens.send(nil)
            for character in characters.values { character.renderable?.clear() }
            lastSelection = nil
            throw FabricError(.execution(.failed), severity: .recoverable, message: error.localizedDescription, underlyingError: error)
        }
        if let loadError = (motionFrame?.bvh == nil ? cameraError : nil) ?? loadError ?? castError
        {
            throw FabricError(
                .execution(.failed), severity: .recoverable, message: loadError.localizedDescription, underlyingError: loadError
            )
        }
    }

    private func updateCharacters(_ inputs: [NodePort<PortValue>], forExport: Bool) -> Error?
    {
        let ids = Set(inputs.map(\.id))
        for id in characters.keys where !ids.contains(id)
        {
            characters.removeValue(forKey: id)?.detach(from: captureSpace)
            lastSelection = nil
        }
        let directory = graph?.fileReferenceBaseURL
        var firstError: Error?
        for port in inputs
        {
            let existing = characters[port.id]
            guard existing == nil || existing?.isLoading == true || port.valueDidChange || directory != characterDirectory else { continue }
            let character = existing ?? StageCharacter()
            characters[port.id] = character
            do
            {
                if try character.update(value: port.value, directory: directory, parent: captureSpace, context: context, forExport: forExport)
                {
                    lastSelection = nil
                }
            }
            catch
            {
                if character.isLoading || character.renderable != nil { character.detach(from: captureSpace) }
                lastSelection = nil
                if firstError == nil { firstError = error }
            }
        }
        characterDirectory = directory
        return firstError
    }

    private func poseCast(frame: MocapFramePayload, selection: MocapFrameSelection, assignments: [Assignment],
                          tracks: [String], defaultPort: NodePort<PortValue>) throws -> Error?
    {
        let defaultModel = characters[defaultPort.id]?.renderable
        if let bvh = frame.bvh
        {
            for assignment in assignments { characters[assignment.character.id]?.renderable?.clear() }
            try defaultModel?.prepare(bvh)
            return nil
        }

        // The first configured assignment claims the detection. Untracked captures use the default.
        var owners: [Int: UUID] = [:]
        var assignmentError: Error?
        for (assignment, text) in zip(assignments, tracks) where !text.isEmpty
        {
            do
            {
                guard let id = UInt64(text) else { throw PerformerResourceError.invalidTrackID }
                if let index = try frame.detectionIndex(forTrackID: id), owners[index] == nil
                {
                    owners[index] = assignment.character.id
                }
            }
            catch { if assignmentError == nil { assignmentError = error } }
        }
        struct Candidate
        {
            let owner: UUID
            let person: MocapRigPerson
            let assigned: Bool
        }
        let candidates = frame.people.enumerated().compactMap { index, person -> Candidate? in
            let assigned = owners[index]
            let owner = assigned ?? defaultPort.id
            guard characters[owner]?.renderable != nil else { return nil }
            return Candidate(owner: owner, person: person, assigned: assigned != nil)
        }
        let selected = selection.select(candidates, confidence: \.person.confidence, prioritized: { $0.assigned })
        let groups = Dictionary(grouping: selected, by: \.owner)
        for (id, character) in characters
        {
            try character.renderable?.prepare(groups[id]?.map(\.person) ?? [])
        }
        return assignmentError
    }

    private func updateMotionFrame() throws
    {
        let input: NodePort<MocapFramePayload.Values> = port(named: "inputMocapFrame")
        guard !didReadMotionFrame || input.valueDidChange else { return }
        didReadMotionFrame = true
        defer { previewFrame.withLock { $0 = motionFrame } }
        motionFrame = nil
        lastSelection = nil
        if let values = input.value, !values.isEmpty
        {
            motionFrame = try MocapFramePayload(values: values)
        }
        else
        {
            for character in characters.values { character.renderable?.clear() }
        }
    }

    private func updateBoundingBox()
    {
        let draw: ParameterPort<Bool> = port(named: "inputDrawBoundingBox")
        guard draw.value == true, sceneObject.visible,
              let bounds = characters.values.compactMap({ $0.renderable?.captureBounds }).reduce(nil as Bounds?, { union, next in
                  union.map { mergeBounds($0, next) } ?? next
              })
        else
        {
            boundingBox?.visible = false
            return
        }
        let size = bounds.max - bounds.min
        guard size.x.isFinite, size.y.isFinite, size.z.isFinite, size.x > 0, size.y > 0, size.z > 0
        else
        {
            boundingBox?.visible = false
            return
        }

        let mesh: Mesh
        if let boundingBox { mesh = boundingBox }
        else
        {
            mesh = makeBoundingBox()
            captureSpace.add(mesh)
            boundingBox = mesh
        }
        let center = bounds.min + 0.5 * size
        if mesh.position != center { mesh.position = center }
        if mesh.scale != size { mesh.scale = size }
        mesh.visible = true
    }

    private func makeBoundingBox() -> Mesh
    {
        let corners: [SIMD3<Float>] = [
            [-0.5, -0.5, -0.5], [0.5, -0.5, -0.5], [0.5, 0.5, -0.5], [-0.5, 0.5, -0.5],
            [-0.5, -0.5, 0.5], [0.5, -0.5, 0.5], [0.5, 0.5, 0.5], [-0.5, 0.5, 0.5],
        ]
        let indices = [0, 1, 1, 2, 2, 3, 3, 0, 4, 5, 5, 6, 6, 7, 7, 4, 0, 4, 1, 5, 2, 6, 3, 7]
        let geometry = Geometry(context: context, primitiveType: .line)
        geometry.addAttribute(Float3BufferAttribute(defaultValue: .zero, data: indices.map { corners[$0] }), for: .Position)
        let material = BasicColorMaterial(context: context, color: [0.2, 0.9, 1, 1])
        material.depthWriteEnabled = false
        let mesh = Mesh(context: context, label: "Performer Bounding Box", geometry: geometry, material: material)
        mesh.castShadow = false
        return mesh
    }
}
