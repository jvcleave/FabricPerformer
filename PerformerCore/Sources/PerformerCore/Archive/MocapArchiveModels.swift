import Foundation
import MocapData

public enum MocapArchiveFormat
{
    public static let version = RigMotionArchiveCodec.version
    public static let maximumPeoplePerFrame = MocapData.MocapArchiveFormat.maximumPeoplePerFrame
    public static let maximumFrameCount = MocapData.MocapArchiveFormat.maximumFrameCount
    public static let maximumFrameRate = MocapData.MocapArchiveFormat.maximumFrameRate
    public static let maximumDimension = MocapData.MocapArchiveFormat.maximumDimension
}

public typealias MocapArchiveMetadata = MocapData.MocapArchiveMetadata

extension MocapData.MocapArchiveMetadata
{
    public var sourceSize: SIMD2<Float>
    {
        SIMD2(Float(encodedWidth), Float(encodedHeight))
    }
}

public struct MocapRigPerson: Sendable
{
    public static let jointCount = RigMotionPerson.jointCount
    public static let skinningTransformCount = jointCount * 16

    public let confidence: Float
    public let skinningTransforms: [Float]
    public let translation: SIMD3<Float>
    public let faceWeights: SIMD3<Float>?

    public init(confidence: Float, skinningTransforms: [Float], translation: SIMD3<Float>, faceWeights: SIMD3<Float>? = nil)
    {
        self.confidence = confidence
        self.skinningTransforms = skinningTransforms
        self.translation = translation
        self.faceWeights = faceWeights
    }
}
