import SwiftUI

struct ScenesAndRulesView: View {
    @ObservedObject var manager: WallpaperManager
    @State private var showSaveSceneAlert = false
    @State private var newSceneName = ""
    @State private var showAddRuleSheet = false

    @State private var ruleName = ""
    @State private var ruleCondition: RuleConditionKind = .onBattery
    @State private var ruleAction: RuleActionKind = .setShaderFPS24
    @State private var ruleBundleID = ""
    @State private var ruleWallpaperID: UUID? = nil

    var body: some View {
        Form {
            Section {
                if manager.settings.scenes.isEmpty {
                    Text(L10n.t("Сохраните текущую комбинацию (обои + эффекты + частицы + часы + виджеты) в сцену для переключения в 1 клик.", "Save your current setup (wallpaper + effects + particles + clock + widgets) as a 1-click scene."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10)], spacing: 10) {
                        ForEach(manager.settings.scenes) { scene in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(scene.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Spacer()
                                    Button(role: .destructive) {
                                        manager.deleteScene(scene)
                                    } label: {
                                        Image(systemName: "trash").font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                }
                                Text([
                                    scene.particles.style != .none ? scene.particles.style.title : nil,
                                    scene.clockOverlay.enabled ? L10n.t("Часы", "Clock") : nil,
                                    scene.widgets.hasAnyEnabled ? L10n.t("Виджеты", "Widgets") : nil,
                                    scene.audioVisualizer.enabled ? L10n.t("Аудио", "Audio") : nil
                                ].compactMap { $0 }.joined(separator: " • "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Button(L10n.t("Применить", "Apply")) {
                                    manager.applyScene(scene)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(10)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                HStack {
                    Text(L10n.t("Многослойные сцены (HikariScene)", "Multi-Layer Scenes"))
                    Spacer()
                    Button(L10n.t("+ Сохранить текущую сцену", "+ Save Current Scene")) {
                        newSceneName = ""
                        showSaveSceneAlert = true
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            Section {
                if manager.settings.automationRules.isEmpty {
                    Text(L10n.t("Создайте правила «Если → То», чтобы Hikari сам подстраивался под батарею, ночь, мониторы и приложения.", "Create If → Then rules so Hikari adapts to battery, night time, monitors, and active apps."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(manager.settings.automationRules) { rule in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { _ in manager.toggleRule(rule.id) }
                            ))
                            .labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name).font(.subheadline.weight(.medium))
                                Text("\(rule.condition.title) → \(rule.action.title)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if manager.activeRuleNames.contains(rule.name) {
                                Text(L10n.t("Активно", "Matched"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.green.opacity(0.2), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                            Button(role: .destructive) {
                                manager.deleteRule(rule)
                            } label: {
                                Image(systemName: "trash").font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                HStack {
                    Text(L10n.t("Движок правил (Rules Engine)", "Automation Rules Engine"))
                    Spacer()
                    Button(L10n.t("+ Добавить правило", "+ Add Rule")) {
                        ruleName = ""
                        ruleCondition = .onBattery
                        ruleAction = .setShaderFPS24
                        ruleBundleID = ""
                        ruleWallpaperID = manager.wallpapers.first?.id
                        showAddRuleSheet = true
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("Сцены и правила", "Scenes & Rules"))
        .alert(L10n.t("Сохранить сцену", "Save Scene"), isPresented: $showSaveSceneAlert) {
            TextField(L10n.t("Например: Ночной фокус", "e.g. Night Focus"), text: $newSceneName)
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
            Button(L10n.t("Сохранить", "Save")) { manager.saveCurrentScene(name: newSceneName) }
        }
        .sheet(isPresented: $showAddRuleSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.t("Новое правило автоматизации", "New Automation Rule"))
                    .font(.headline)
                Form {
                    TextField(L10n.t("Название", "Name"), text: $ruleName)
                    Picker(L10n.t("Если", "If"), selection: $ruleCondition) {
                        ForEach(RuleConditionKind.allCases) { c in Text(c.title).tag(c) }
                    }
                    if ruleCondition == .appActive {
                        TextField("Bundle ID (com.apple.dt.Xcode)", text: $ruleBundleID)
                    }
                    Picker(L10n.t("То", "Then"), selection: $ruleAction) {
                        ForEach(RuleActionKind.allCases) { a in Text(a.title).tag(a) }
                    }
                    if ruleAction == .switchToWallpaper {
                        Picker(L10n.t("Обои", "Wallpaper"), selection: $ruleWallpaperID) {
                            ForEach(manager.wallpapers) { item in Text(item.name).tag(Optional(item.id)) }
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(height: 220)
                HStack {
                    Spacer()
                    Button(L10n.t("Отмена", "Cancel")) { showAddRuleSheet = false }
                    Button(L10n.t("Создать", "Create")) {
                        let name = ruleName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let rule = AutomationRule(
                            name: name.isEmpty ? "\(ruleCondition.title)" : name,
                            condition: ruleCondition,
                            matchBundleID: ruleCondition == .appActive ? ruleBundleID : nil,
                            action: ruleAction,
                            targetWallpaperID: ruleAction == .switchToWallpaper ? ruleWallpaperID : nil
                        )
                        manager.addRule(rule)
                        showAddRuleSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(18)
            .frame(width: 440)
        }
    }
}
