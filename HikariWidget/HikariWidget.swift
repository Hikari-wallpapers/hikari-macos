import SwiftUI
import WidgetKit

/// WidgetKit scaffold ready to embed in an Xcode App Extension target signed with a Developer Team ID.
/// Reads shared state written by Hikari's WallpaperManager to:
///   ~/Library/Application Support/Hikari/shared_widget_state.json
struct HikariWidgetEntry: TimelineEntry {
    let date: Date
    let wallpaperName: String
    let isPaused: Bool
    let playlistName: String?
}

struct HikariWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> HikariWidgetEntry {
        HikariWidgetEntry(date: Date(), wallpaperName: "Aurora (Metal)", isPaused: false, playlistName: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (HikariWidgetEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HikariWidgetEntry>) -> Void) {
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 5, to: Date()) ?? Date().addingTimeInterval(300)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry() -> HikariWidgetEntry {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let url = base.appendingPathComponent("Hikari/shared_widget_state.json")
        if let data = try? Data(contentsOf: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return HikariWidgetEntry(
                date: Date(),
                wallpaperName: json["activeName"] as? String ?? "Hikari",
                isPaused: json["isPaused"] as? Bool ?? false,
                playlistName: json["activePlaylistName"] as? String
            )
        }
        return HikariWidgetEntry(date: Date(), wallpaperName: "Hikari", isPaused: false, playlistName: nil)
    }
}

struct HikariWidgetView: View {
    let entry: HikariWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "sparkles.tv")
                    .foregroundStyle(.cyan)
                Text("Hikari")
                    .font(.caption.weight(.semibold))
                Spacer()
                Circle()
                    .fill(entry.isPaused ? Color.orange : Color.green)
                    .frame(width: 7, height: 7)
            }
            Spacer()
            Text(entry.wallpaperName)
                .font(.headline)
                .lineLimit(1)
            if let playlist = entry.playlistName {
                Text(playlist)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 8) {
                Link(destination: URL(string: "hikari://toggle")!) {
                    Image(systemName: entry.isPaused ? "play.fill" : "pause.fill")
                }
                Link(destination: URL(string: "hikari://next")!) {
                    Image(systemName: "forward.end.fill")
                }
                Link(destination: URL(string: "hikari://shuffle")!) {
                    Image(systemName: "shuffle")
                }
            }
            .font(.caption)
        }
        .padding()
    }
}
