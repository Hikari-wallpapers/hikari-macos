import AppKit
import SwiftUI

/// Lightweight non-activating translucent HUD displayed briefly when switching wallpapers or scenes.
@MainActor
final class SwitchHUDWindow {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?

    func show(title: String, subtitle: String?, thumbnail: NSImage?, duration: TimeInterval = 1.6) {
        hideWorkItem?.cancel()

        let content = HStack(spacing: 12) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "sparkles.tv")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)

        let hosting = NSHostingView(rootView: content)
        let size = hosting.fittingSize

        let win: NSPanel
        if let existing = panel {
            win = existing
        } else {
            win = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            win.level = .floating
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = true
            win.ignoresMouseEvents = true
            win.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            panel = win
        }

        win.contentView = hosting
        if let screen = NSScreen.main {
            let x = screen.visibleFrame.midX - size.width * 0.5
            let y = screen.visibleFrame.maxY - size.height - 28
            win.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }
        win.alphaValue = 0.0
        win.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            win.animator().alphaValue = 1.0
        }

        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 0.0
            }, completionHandler: {
                panel.orderOut(nil)
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func hide() {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)
    }
}
