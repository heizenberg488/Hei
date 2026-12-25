import SwiftUI
import PhotosUI
import AVKit

struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "." + received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Movie(url: copy)
        }
    }
}

struct EditorView: View {
    @State private var item: PhotosPickerItem?
    @State private var source: URL?
    @State private var player = AVPlayer()
    @State private var duration = 0.0
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var exported: URL?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        VStack(spacing: 16) {
            PhotosPicker("اختر فيديو", selection: $item, matching: .videos)
                .disabled(busy)
            if source != nil && duration > 0 {
                VideoPlayer(player: player)
                Text("البداية: \(start, specifier: "%.1f") ث")
                Slider(value: $start, in: 0...duration) { editing in if !editing { preview() } }
                Text("النهاية: \(end, specifier: "%.1f") ث")
                Slider(value: $end, in: 0...duration) { editing in if !editing { preview() } }
                Button("تصدير") { Task { await export() } }
                    .disabled(busy || end <= start)
                if let exported { ShareLink("مشاركة أو حفظ", item: exported) }
            }
            if busy { ProgressView() }
            Text(message)
        }
        .padding()
        .onChange(of: item) { Task { await load() } }
        .onChange(of: start) { exported = nil }
        .onChange(of: end) { exported = nil }
    }

    func load() async {
        guard let item else { return }
        busy = true
        defer { busy = false }
        do {
            guard let movie = try await item.loadTransferable(type: Movie.self) else { return }
            let length = try await AVURLAsset(url: movie.url).load(.duration).seconds
            source = movie.url
            duration = length
            start = 0
            end = length
            exported = nil
            message = ""
            player.replaceCurrentItem(with: AVPlayerItem(url: movie.url))
        } catch {
            message = "فشل الاستيراد: \(error.localizedDescription)"
        }
    }

    func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    func preview() {
        guard end > start else { return }
        player.currentItem?.forwardPlaybackEndTime = time(end)
        player.seek(to: time(start), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func export() async {
        guard let source,
              let session = AVAssetExportSession(asset: AVURLAsset(url: source),
                                                 presetName: AVAssetExportPresetHighestQuality)
        else { return }
        busy = true
        defer { busy = false }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        session.timeRange = CMTimeRange(start: time(start), end: time(end))
        await session.export()
        if session.status == .completed {
            exported = output
            message = "تم التصدير"
        } else {
            message = "فشل التصدير: \(session.error?.localizedDescription ?? "")"
        }
    }
}
