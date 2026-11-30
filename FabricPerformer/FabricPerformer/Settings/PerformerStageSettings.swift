import PerformerCore
import Fabric
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct PerformerStageSettings: NodeSettings
{
    var performerCount = 1
    static let maximumPerformers = MocapArchiveFormat.maximumPeoplePerFrame

    var sourceCameraUSDZ: URL?
    var storeAbsoluteCameraPath: Bool?

    func resolvedURL(relativeTo directory: URL?) -> URL?
    {
        PerformerResources.resolveFileURL(sourceCameraUSDZ, relativeTo: directory)
    }

    func forSaving(relativeTo directory: URL?) -> Self
    {
        var saved = self
        saved.sourceCameraUSDZ = PerformerResources.fileURLForSaving(
            sourceCameraUSDZ,
            relativeTo: directory,
            storeAbsolutePath: storeAbsoluteCameraPath == true
        )
        return saved
    }
}

struct PerformerStageSettingsView: View
{
    @State var performerCount: Int
    let setPerformerCount: (Int) -> Void
    @State var cameraURL: URL?
    let storesAbsolutePath: Bool
    let selectCamera: (URL?) -> Void
    let setPathStorage: (Bool) -> Void
    @State private var isChoosingCamera = false

    var body: some View
    {
        Form
        {
            Section("Cast")
            {
                Text("Performers: \(performerCount)")
                Button("Add Performer") {
                    performerCount += 1
                    setPerformerCount(performerCount)
                }.disabled(performerCount >= PerformerStageSettings.maximumPerformers)
                Button("Remove Last Performer") {
                    performerCount -= 1
                    setPerformerCount(performerCount)
                }.disabled(performerCount == 0)
            }
            Section("Source Camera")
            {
                if let cameraURL { Text(cameraURL.lastPathComponent) }
                Button("Choose Source Camera USDZ…") { isChoosingCamera = true }
                if cameraURL != nil
                {
                    Button("Use Capture Camera")
                    {
                        cameraURL = nil
                        selectCamera(nil)
                    }
                    StoreAbsolutePathToggle(isOn: storesAbsolutePath, update: setPathStorage)
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $isChoosingCamera, allowedContentTypes: [.usdz]) { result in
            if case let .success(url) = result
            {
                cameraURL = url.standardizedFileURL
                selectCamera(cameraURL)
            }
        }
    }
}
