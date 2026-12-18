import AppKit
import SwiftUI

struct DesktopClockOverlayView: View {
    let settings: ClockOverlaySettings
    let isDarkWallpaper: Bool
    let isPaused: Bool

    @State private var now = Date()

    private var textColor: Color {
        if settings.autoContrast {
            return isDarkWallpaper ? .white : Color(white: 0.12)
        }
        return Color.fromHex(settings.textHex, default: .white)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        if settings.use24Hour {
            formatter.dateFormat = settings.showSeconds ? "HH:mm:ss" : "HH:mm"
        } else {
            formatter.dateFormat = settings.showSeconds ? "h:mm:ss" : "h:mm"
        }
        return formatter.string(from: now)
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L10n.isEnglish ? "en_US" : "ru_RU")
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter.string(from: now).capitalized
    }

    private var clockFont: Font {
        let size = CGFloat(max(24, min(180, settings.fontSize)))
        switch settings.style {
        case .minimal:
            return .system(size: size, weight: .ultraLight, design: .default)
        case .bold:
            return .system(size: size, weight: .bold, design: .rounded)
        case .mono:
            return .system(size: size, weight: .light, design: .monospaced)
        case .editorial:
            return .system(size: size, weight: .regular, design: .serif)
        }
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch settings.position {
        case .topLeft, .bottomLeft: return .leading
        case .topRight, .bottomRight: return .trailing
        case .center, .topCenter: return .center
        }
    }

    private var frameAlignment: Alignment {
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
        TimelineView(.periodic(from: .now, by: settings.showSeconds ? 1.0 : 15.0)) { context in
            let _ = context.date
            VStack(alignment: horizontalAlignment, spacing: 4) {
                Text(formattedTime(context.date))
                    .font(clockFont)
                    .monospacedDigit()
                if settings.showDate {
                    Text(formattedDate(context.date))
                        .font(.system(size: CGFloat(max(12, settings.fontSize * 0.24)), weight: .medium, design: .default))
                        .opacity(0.82)
                }
            }
            .foregroundStyle(textColor.opacity(settings.opacity))
            .shadow(color: (isDarkWallpaper ? Color.black : Color.white).opacity(0.35), radius: 14, y: 3)
            .padding(.horizontal, 52)
            .padding(.vertical, settings.position == .topCenter || settings.position == .topLeft || settings.position == .topRight ? 76 : 64)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
        }
        .allowsHitTesting(false)
    }

    private func formattedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        if settings.use24Hour {
            formatter.dateFormat = settings.showSeconds ? "HH:mm:ss" : "HH:mm"
        } else {
            formatter.dateFormat = settings.showSeconds ? "h:mm:ss" : "h:mm"
        }
        return formatter.string(from: date)
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L10n.isEnglish ? "en_US" : "ru_RU")
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter.string(from: date).capitalized
    }
}
