import SwiftUI

struct OnboardingView: View {
    @ObservedObject var manager: WallpaperManager
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0

    var body: some View {
        VStack(spacing: 22) {
            Spacer()

            Group {
                switch step {
                case 0:
                    onboardingPage(
                        icon: "sparkles.tv",
                        title: L10n.t("Добро пожаловать в Hikari", "Welcome to Hikari"),
                        subtitle: L10n.t(
                            "Живые видео-обои, процедурные Metal-шейдеры (120 fps), GIF/WebP, фото с Ken Burns и HTML5 сцены — с одним общим аппаратным декодером.",
                            "Live video wallpapers, 120 fps Metal shaders, GIF/WebP, Ken Burns photos, and HTML5 scenes powered by a single shared hardware decoder."
                        )
                    )
                case 1:
                    onboardingPage(
                        icon: "bolt.shield.fill",
                        title: L10n.t("Умная автопауза и энергия", "Smart Auto-Pause & Battery"),
                        subtitle: L10n.t(
                            "Hikari автоматически останавливает рендеринг для перекрытого монитора, при перегреве, на батарее или при фокусе на выбранных приложениях.",
                            "Hikari pauses decoding per display when covered by fullscreen apps, during thermal pressure, on battery, or for excluded apps."
                        )
                    )
                default:
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(Color.accentColor)
                        Text(L10n.t("Быстрая настройка", "Quick Setup"))
                            .font(.title.weight(.bold))
                        Toggle(L10n.t("Синхронизировать статичный кадр со всеми Spaces", "Sync static wallpaper across all Spaces"), isOn: $manager.settings.syncSystemWallpaper)
                        Toggle(L10n.t("Пауза при полноэкранных приложениях", "Auto-pause when occluded by fullscreen apps"), isOn: $manager.settings.pauseWhenOccluded)
                        Toggle(L10n.t("Отключать эффекты Core Image на батарее", "Disable Core Image filters on battery"), isOn: $manager.settings.disableEffectsOnBattery)
                        Button(L10n.t("Добавить свои обои сейчас…", "Import wallpapers now…")) {
                            manager.importWallpapersViaPanel()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 36)
                }
            }

            Spacer()

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 8, height: 8)
                    }
                }
                Spacer()
                if step > 0 {
                    Button(L10n.t("Назад", "Back")) { step -= 1 }
                }
                Button(step < 2 ? L10n.t("Далее", "Next") : L10n.t("Начать", "Get Started")) {
                    if step < 2 {
                        step += 1
                    } else {
                        manager.settings.hasCompletedOnboarding = true
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(20)
        }
        .frame(width: 520, height: 390)
    }

    private func onboardingPage(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.title.weight(.bold))
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}
