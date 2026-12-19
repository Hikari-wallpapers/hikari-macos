import SwiftUI

struct DesktopWidgetsOverlayView: View {
    let settings: DesktopWidgetsSettings
    let weather: WeatherSnapshot?
    let track: NowPlayingTrack?
    let cpuPercent: Double
    let memoryMB: Double
    let isDark: Bool

    private var alignment: Alignment {
        switch settings.position {
        case .center: return .center
        case .topCenter: return .top
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if settings.showWeather, let weather {
                HStack(spacing: 8) {
                    Image(systemName: weather.symbolName)
                        .foregroundStyle(.yellow)
                    Text(weather.formattedTemp)
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
            }

            if settings.showNowPlaying, let track, !track.title.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: track.isPlaying ? "music.note" : "pause.fill")
                        .font(.caption)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        if !track.artist.isEmpty {
                            Text(track.artist)
                                .font(.caption2)
                                .opacity(0.78)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }

            if settings.showSystemMetrics {
                HStack(spacing: 12) {
                    Label(String(format: "CPU %.0f%%", cpuPercent), systemImage: "cpu")
                    Label(String(format: "%.0f MB", memoryMB), systemImage: "memorychip")
                }
                .font(.caption2.monospacedDigit().weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .foregroundStyle(isDark ? .white : .black)
        .opacity(settings.opacity)
        .padding(.horizontal, 36)
        .padding(.vertical, 52)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .allowsHitTesting(false)
    }
}
