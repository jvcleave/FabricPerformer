import AppKit
import SwiftUI

struct MotionDataSettingsView: View
{
    let archiveSection: MotionArchiveSettingsSection
    let analysis: () -> MotionAnalysisState
    let setLogging: (Bool) -> Void
    @State private var showsAnalysis = false

    var body: some View
    {
        Form
        {
            Section
            {
                Button(showsAnalysis ? "Hide Analysis" : "Show Analysis", systemImage: "waveform.path.ecg")
                {
                    showsAnalysis.toggle()
                }

                if showsAnalysis
                {
                    TimelineView(.periodic(from: .now, by: 0.15)) { _ in
                        let state = analysis()
                        VStack(alignment: .leading, spacing: 8)
                        {
                            Toggle("Log Track Changes", isOn: Binding(get: { state.logsTracks }, set: setLogging))
                                .disabled(!state.logsTracks && state.frame?.hasTracks != true)
                                .help("Write track appearances, disappearances, and detection match changes to Console.")
                            if let frame = state.frame
                            {
                                let summary = frame.summary
                                Button("Copy Frame Summary", systemImage: "doc.on.doc")
                                {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(summary, forType: .string)
                                }
                                Text(verbatim: summary)
                                    .monospacedDigit()
                                    .textSelection(.enabled)
                            }
                            else
                            {
                                Text(state.error ?? "Choose a recording and play the graph to inspect a frame.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            archiveSection
        }
        .formStyle(.grouped)
    }
}
