import SwiftUI
import UniformTypeIdentifiers

struct MotionArchiveSettingsSection: View
{
    var acceptsBVH = false
    @State var archiveURL: URL?
    let storesAbsolutePath: Bool
    let selectArchive: (URL?) -> Void
    let setPathStorage: (Bool) -> Void

    @State private var isChoosingArchive = false

    var body: some View
    {
        Section("Motion Recording")
        {
            if let archiveURL { Text(archiveURL.lastPathComponent) }
            Button("Choose Motion Recording", systemImage: "doc")
            {
                isChoosingArchive = true
            }
            if archiveURL != nil
            {
                Button("Clear Motion Recording", systemImage: "xmark.circle")
                {
                    archiveURL = nil
                    selectArchive(nil)
                }
            }
            StoreAbsolutePathToggle(isOn: storesAbsolutePath, update: setPathStorage)
        }
        .fileImporter(
            isPresented: $isChoosingArchive,
            allowedContentTypes: [
                UTType(filenameExtension: "bin") ?? .data,
            ] + (acceptsBVH ? [UTType(filenameExtension: "bvh") ?? .data] : [])
        ) { result in
            if case let .success(url) = result
            {
                let selectedURL = url.standardizedFileURL
                archiveURL = selectedURL
                selectArchive(selectedURL)
            }
        }
    }
}
