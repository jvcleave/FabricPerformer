import PerformerCore
import Fabric
import Foundation
import Metal
import Satin
import simd

public final class PerformerStageCameraNode: ObjectNode<PerspectiveCamera>
{
    public override class var name: String { "Performer Stage Camera" }
    public override class var nodeDescription: String { "Frame motion playback using the capture eye from Performer Stage." }

    public override class var nodeType: Node.NodeType { .Object(objectType: .Camera) }
    public override class var nodeExecutionMode: Node.ExecutionMode { .Consumer }
    public override class var nodeTimeMode: Node.TimeMode { .None }
    public static let defaultSourceSize = SIMD2<Float>(1920, 1080)
    public static let defaultOrientation = SIMD4<Float>(0, 0, 0, 1)

    private static let followPerformer = "Follow Performer"
    private static let previousFollowPerformer = "Follow Character"
    private static let nearPlane: Float = 0.01
    private static let farPlane: Float = 500

    private lazy var camera = PerspectiveCamera(
        context: context,
        position: .zero,
        near: Self.nearPlane,
        far: Self.farPlane
    )
    private var viewportAspectRatio: Float = 1

    private var motionFraming: StageMotionFraming?
    private var followsView = false
    private var authoredLens: (fieldOfView: Float, aspect: Float, near: Float, far: Float)?

    public required init(context: Context)
    {
        super.init(context: context)
    }

    public required init(from decoder: Decoder) throws
    {
        try super.init(from: decoder)
        let framing: ParameterPort<String> = port(named: "inputFraming")
        if framing.value == Self.previousFollowPerformer { framing.value = Self.followPerformer }
    }

    public override class func registerPorts(context: Context) -> [(name: String, port: Fabric.Port)]
    {
        let objectPorts = super.registerPorts(context: context).filter
        {
            ["inputPosition", "inputScale", "inputOrientation"].contains($0.name) == false
        }

        return [
            (
                "inputFraming",
                ParameterPort(parameter: StringParameter("Framing", "Auto", ["Auto", "Frame All", followPerformer], .dropdown,
                                                         "Frame the full BVH path or follow its performer"))
            ),
            (
                "inputCameraLens",
                NodePort<[String: Float]>(
                    name: "Camera Lens", kind: .Inlet, description: "Optional authored perspective lens from Performer Stage"
                )
            ),
            (
                "inputCameraTransform",
                NodePort<simd_float4x4>(
                    name: "Camera Transform", kind: .Inlet, description: "Connect Camera Transform from Performer Stage"
                )
            ),
            (
                "inputSourceSize",
                ParameterPort(
                    parameter: Float2Parameter(
                        "Source Size",
                        defaultSourceSize,
                        .inputfield,
                        "Encoded source width and height from Motion Data"
                    )
                )
            ),
            (
                "inputOrientation",
                ParameterPort(
                    parameter: Float4Parameter(
                        "Orientation",
                        defaultOrientation,
                        .inputfield,
                        "Camera orientation as a quaternion; identity looks along -Z"
                    )
                )
            ),
            (
                "inputScale",
                ParameterPort(
                    parameter: Float3Parameter(
                        "Scale",
                        .one,
                        .inputfield,
                        "Scales the camera view"
                    )
                )
            ),
            (
                "inputPosition",
                ParameterPort(
                    parameter: Float3Parameter(
                        "Position",
                        .zero,
                        .inputfield,
                        "Camera position; the capture is calibrated at the origin"
                    )
                )
            ),
        ] + objectPorts
    }

    public var inputSourceSize: ParameterPort<SIMD2<Float>>
    {
        port(named: "inputSourceSize")
    }

    public override var object: PerspectiveCamera? { camera }

    public override func startExecution(renderer: GraphRenderer) throws
    {
        try super.startExecution(renderer: renderer)
        applyLocalPose()
        updateProjection()
    }

    private func applyLocalPose()
    {
        camera.position = inputPosition.value ?? .zero
        camera.scale = inputScale.value ?? .one
        camera.orientation = safeOrientation(
            inputOrientation.value ?? Self.defaultOrientation
        )
    }

    public override func evaluate(object: Object?, atTime: TimeInterval) -> Bool
    {
        let shouldUpdate = super.evaluate(object: object, atTime: atTime)

        if inputOrientation.valueDidChange
        {
            camera.orientation = safeOrientation(
                inputOrientation.value ?? Self.defaultOrientation
            )
        }
        if inputSourceSize.valueDidChange
        {
            updateProjection()
        }

        return shouldUpdate || inputSourceSize.valueDidChange
    }

    public override func resize(
        size: (width: Float, height: Float),
        scaleFactor: Float
    )
    {
        guard size.width.isFinite,
              size.height.isFinite,
              size.width > 0,
              size.height > 0
        else { return }

        viewportAspectRatio = size.width / size.height
        updateProjection()
    }

    private func safeOrientation(_ vector: SIMD4<Float>) -> simd_quatf
    {
        let lengthSquared = simd_length_squared(vector)
        guard lengthSquared.isFinite, lengthSquared > 0 else
        {
            return simd_quatf(vector: Self.defaultOrientation)
        }
        return simd_quatf(vector: vector / sqrt(lengthSquared))
    }

    private func updateProjection()
    {
        if let motionFraming
        {
            let mode: ParameterPort<String> = port(named: "inputFraming")
            let follow = mode.value == Self.followPerformer || mode.value == Self.previousFollowPerformer
            motionFraming.apply(to: camera, aspect: viewportAspectRatio, follow: follow)
            return
        }
        guard let lens = authoredLens else
        {
            guard let projection = try? CaptureCameraProjection(
                      sourceSize: inputSourceSize.value ?? Self.defaultSourceSize
                  ),
                  let fieldOfView = try? projection.verticalFieldOfView(
                      viewportAspectRatio: viewportAspectRatio
                  )
            else { return }

            camera.near = Self.nearPlane
            camera.far = Self.farPlane
            camera.aspect = viewportAspectRatio
            camera.fov = fieldOfView
            return
        }
        // Fit the entire authored aperture when the destination aspect ratio changes.
        let fit = max(1, lens.aspect / viewportAspectRatio)
        camera.near = lens.near
        camera.far = lens.far
        camera.aspect = viewportAspectRatio
        camera.fov = 2 * atan(tan(lens.fieldOfView * .pi / 360) * fit) * 180 / .pi
    }

    public override func execute(
        renderer: GraphRenderer,
        executionInfo: GraphExecutionInfo,
        renderPassDescriptor: MTLRenderPassDescriptor,
        commandBuffer: MTLCommandBuffer
    ) throws
    {
        let lensPort: NodePort<[String: Float]> = port(named: "inputCameraLens")
        if lensPort.valueDidChange
        {
            authoredLens = nil
            motionFraming = nil
            if let values = lensPort.value, values["creatorBVHVersion"] != nil
            {
                motionFraming = try StageMotionFraming(values: values)
            }
            else if let values = lensPort.value
            {
                guard let fov = values["verticalFieldOfView"], fov > 0, fov < 180,
                      let aspect = values["aspectRatio"], aspect.isFinite, aspect > 0,
                      let near = values["nearClip"], near > 0,
                      let far = values["farClip"], far.isFinite, far > near
                else
                {
                    updateProjection()
                    throw FabricError(.execution(.failed), severity: .recoverable, message: "Invalid authored Camera Lens.")
                }
                authoredLens = (fov, aspect, near, far)
            }
            updateProjection()
        }
        let transformPort: NodePort<simd_float4x4> = port(named: "inputCameraTransform")
        let viewTransform = transformPort.value
        if let viewTransform
        {
            let determinant = simd_determinant(viewTransform)
            guard determinant.isFinite, determinant != 0
            else
            {
                throw FabricError(.execution(.failed), severity: .recoverable, message: "Camera Transform must be finite and invertible.")
            }
        }
        else if followsView
        {
            applyLocalPose()
        }
        _ = evaluate(object: camera, atTime: executionInfo.timing.time)
        if motionFraming != nil
        {
            updateProjection()
            followsView = true
            return
        }
        if let viewTransform, object?.worldMatrix != viewTransform
        {
            object?.worldMatrix = viewTransform
        }
        followsView = viewTransform != nil
    }
}
