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
    let castRows: @MainActor () -> [CastAssignmentRow]
    let castRecording: @MainActor () -> CastRecording?
    let liveFrame: () -> MocapFramePayload?
    let setTrack: @MainActor (String, UUID) -> Void
    @State private var picking: UUID?
    @State var performerCount: Int
    let setPerformerCount: (Int) -> Void
    @State var cameraURL: URL?
    let storesAbsolutePath: Bool
    let selectCamera: (URL?) -> Void
    let setPathStorage: (Bool) -> Void
    @State private var isChoosingCamera = false

    var body: some View
    {
        if let picking
        {
            StageCastPicker(assignment: picking, rows: castRows, recording: castRecording,
                            liveFrame: liveFrame, assign: setTrack, done: { self.picking = nil })
        }
        else { settingsForm }
    }

    private var settingsForm: some View
    {
        Form
        {
            Section("Cast")
            {
                ForEach(castRows()) { row in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(row.name)
                            if !row.driven {
                                Text(row.track.isEmpty ? "Unassigned" : "Track \(row.track)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if row.driven { Text("Wired Track ID").foregroundStyle(.secondary) }
                        else {
                            Button("Pick from Preview") { picking = row.id }
                                .accessibilityLabel("Pick from Preview for \(row.name)")
                        }
                    }
                }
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
