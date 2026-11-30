import Fabric
import Foundation

/// Entry point discovered when Fabric loads the plug-in bundle.
public final class FabricPerformerPlugin: NSObject, FabricPlugin
{
    public static func pluginDidLoad(bundle: Bundle) {}

    public static func pluginWillUnload() {}

    public static func additionalNodeClasses() -> [Node.Type]
    {
        [
            PerformerNode.self,
            MocapDataNode.self,
            FaceControlsNode.self,
            CharacterInspectorNode.self,
            PerformerStageNode.self,
            PerformerStageCameraNode.self,
        ]
    }
}
