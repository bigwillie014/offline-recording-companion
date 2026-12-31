import SwiftUI

@main
struct RecordingCompanion: App {
    @StateObject private var library = Library()
    var body: some Scene { WindowGroup { LibraryView(library: library) } }
}

struct LibraryView: View {
    @ObservedObject var library: Library
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? Color(red: 0.62, green: 0.87, blue: 0.76) : Color(red: 0.12, green: 0.34, blue: 0.28) }
    private var paper: Color { scheme == .dark ? Color(white: 0.09) : Color(red: 0.97, green: 0.96, blue: 0.93) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Field recordings").font(.system(.largeTitle, design: .serif).bold())
                    Text("A listening archive on your iPhone.").foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(library.sourceStatus, systemImage: library.available == nil ? "antenna.radiowaves.left.and.right.slash" : "antenna.radiowaves.left.and.right")
                            .font(.subheadline.bold()).accessibilityIdentifier("sourceStatus")
                        Spacer()
                        Button { Task { await library.refresh() } } label: {
                            Image(systemName: "arrow.clockwise").frame(minWidth: 36, minHeight: 36)
                        }.accessibilityLabel("Check source").disabled(library.sourceStatus == "Checking source")
                    }
                    if let clip = library.available, library.saved == nil {
                        Text(clip.title).font(.title3.bold())
                        Button { Task { await library.save() } } label: {
                            Label(library.isSaving ? "Saving…" : "Save recording", systemImage: "arrow.down.circle")
                        }.buttonStyle(.borderedProminent).disabled(library.isSaving)
                    } else if library.available == nil, library.saved == nil {
                        Text("Start the sample source on your Mac, then check again.").font(.subheadline)
                    }
                }.padding(16).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 12) {
                    Label("On this iPhone", systemImage: "tray.full").font(.headline)
                    if let item = library.saved { savedCard(item) }
                    else { Text("Your saved recordings will appear here.").foregroundStyle(.secondary) }
                }
                if let problem = library.problem { Text(problem).foregroundStyle(.red) }
            }.padding(22).frame(maxWidth: 620, alignment: .leading)
        }.frame(maxWidth: .infinity).background(paper).tint(accent)
            .task { await library.refresh() }
    }

    private func savedCard(_ item: SavedClip) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(item.clip.title).font(.system(.title, design: .serif).bold())
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geometry in
                    Canvas { context, size in
                        let width = size.width / CGFloat(item.peaks.count)
                        for (index, peak) in item.peaks.enumerated() {
                            let height = max(2, size.height * CGFloat(peak))
                            let bar = CGRect(x: CGFloat(index) * width, y: (size.height - height) / 2,
                                             width: max(1, width * 0.65), height: height)
                            context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(accent))
                        }
                    }.frame(width: geometry.size.width)
                }.frame(height: 48).accessibilityHidden(true)
                Text(String(format: "%.1f seconds · Mono WAV", item.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack {
                Button { library.play() } label: {
                    Label("Play recording", systemImage: "play.fill")
                }.buttonStyle(.borderedProminent).disabled(library.playback == "Playing from archive")
                Text(library.playback).font(.caption).accessibilityIdentifier("playbackState")
            }
            Divider()
            note("Transcript", item.clip.transcript)
            note("Answer", item.clip.answer)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func note(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption.bold()).foregroundStyle(.secondary)
            Text(text)
        }
    }
}
