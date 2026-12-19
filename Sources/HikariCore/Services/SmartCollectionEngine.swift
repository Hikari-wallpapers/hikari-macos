import Foundation

/// Combinator for multi-criteria smart collection filtering.
enum SmartCollectionCombinator: String, Codable, CaseIterable, Sendable {
    case all = "all"
    case any = "any"
}

/// Filter rule evaluated against a single WallpaperItem.
struct SmartCollectionRule: Codable, Hashable, Sendable {
    var mediaKinds: [WallpaperKind]?
    var favoritesOnly: Bool?
    var darkToneOnly: Bool?
    var requiredTag: String?
    var query: String?
    var minWidth: Int?
    var recentDays: Int?

    init(
        mediaKinds: [WallpaperKind]? = nil,
        favoritesOnly: Bool? = nil,
        darkToneOnly: Bool? = nil,
        requiredTag: String? = nil,
        query: String? = nil,
        minWidth: Int? = nil,
        recentDays: Int? = nil
    ) {
        self.mediaKinds = mediaKinds
        self.favoritesOnly = favoritesOnly
        self.darkToneOnly = darkToneOnly
        self.requiredTag = requiredTag
        self.query = query
        self.minWidth = minWidth
        self.recentDays = recentDays
    }
}

/// Dynamic, non-destructive collection of wallpapers computed from rules.
struct SmartCollection: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var iconName: String
    var combinator: SmartCollectionCombinator
    var rules: [SmartCollectionRule]

    init(
        id: String,
        name: String,
        iconName: String = "sparkles",
        combinator: SmartCollectionCombinator = .all,
        rules: [SmartCollectionRule]
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.combinator = combinator
        self.rules = rules
    }
}

/// Evaluates SmartCollection rules over a wallpaper library without mutating it.
enum SmartCollectionEngine {
    static var builtInPresets: [SmartCollection] {
        [
            SmartCollection(
                id: "favorites",
                name: "Favorites",
                iconName: "heart.fill",
                combinator: .all,
                rules: [SmartCollectionRule(favoritesOnly: true)]
            ),
            SmartCollection(
                id: "metal_shaders",
                name: "Metal Shaders",
                iconName: "wand.and.stars",
                combinator: .all,
                rules: [SmartCollectionRule(mediaKinds: [.shader])]
            ),
            SmartCollection(
                id: "dark_mode",
                name: "Dark & Calm",
                iconName: "moon.stars.fill",
                combinator: .all,
                rules: [SmartCollectionRule(darkToneOnly: true)]
            ),
            SmartCollection(
                id: "uhd_videos",
                name: "4K+ Videos",
                iconName: "4k.tv",
                combinator: .all,
                rules: [SmartCollectionRule(mediaKinds: [.video], minWidth: 3840)]
            ),
            SmartCollection(
                id: "recently_added",
                name: "Recently Added",
                iconName: "clock",
                combinator: .all,
                rules: [SmartCollectionRule(recentDays: 7)]
            )
        ]
    }

    static func filter(
        items: [WallpaperItem],
        collection: SmartCollection,
        now: Date = Date()
    ) -> [WallpaperItem] {
        guard !collection.rules.isEmpty else { return items }
        return items.filter { item in
            switch collection.combinator {
            case .all:
                return collection.rules.allSatisfy { matches(item: item, rule: $0, now: now) }
            case .any:
                return collection.rules.contains { matches(item: item, rule: $0, now: now) }
            }
        }
    }

    static func matches(
        item: WallpaperItem,
        rule: SmartCollectionRule,
        now: Date = Date()
    ) -> Bool {
        if let kinds = rule.mediaKinds, !kinds.isEmpty, !kinds.contains(item.kind) {
            return false
        }
        if rule.favoritesOnly == true, !item.isFavorite {
            return false
        }
        if rule.darkToneOnly == true, item.isDarkTone != true {
            return false
        }
        if let requiredTag = rule.requiredTag?.trimmingCharacters(in: .whitespacesAndNewlines),
           !requiredTag.isEmpty {
            let needle = requiredTag.lowercased()
            let hasTag = item.tags.contains { $0.lowercased().contains(needle) }
            if !hasTag { return false }
        }
        if let query = rule.query?.trimmingCharacters(in: .whitespacesAndNewlines),
           !query.isEmpty {
            let needle = query.lowercased()
            let matchesName = item.name.lowercased().contains(needle)
            let matchesTags = item.tags.contains { $0.lowercased().contains(needle) }
            if !matchesName && !matchesTags { return false }
        }
        if let minWidth = rule.minWidth {
            guard let width = parseWidth(from: item.resolution), width >= minWidth else {
                return false
            }
        }
        if let days = rule.recentDays, days > 0 {
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
            if item.addedAt < cutoff { return false }
        }
        return true
    }

    static func parseWidth(from resolution: String?) -> Int? {
        guard let raw = resolution?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else { return nil }
        if raw.contains("8k") { return 7680 }
        if raw.contains("4k") || raw.contains("uhd") { return 3840 }
        let parts = raw.replacingOccurrences(of: "×", with: "x").split(separator: "x")
        if let first = parts.first, let w = Int(first.filter(\.isNumber)), w > 0 {
            return w
        }
        return nil
    }
}
