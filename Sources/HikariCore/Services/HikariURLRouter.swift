import Foundation

/// Typed command parsed from a `hikari://` URL.
enum HikariCommand: Equatable, Sendable {
    case next
    case previous
    case pause
    case resume
    case togglePlayback
    case mute
    case unmute
    case preset(name: String)
    case wallpaper(id: String)
    case showHUD
    case syncICloud
    case cleanCache
    case copyDiagnostics
}

/// Errors returned when a `hikari://` URL is invalid or unsupported.
enum HikariURLRouteError: Error, Equatable, Sendable {
    case invalidScheme(String?)
    case unknownCommand(String)
    case missingArgument(String)
}

/// Centralized parser for `hikari://` deep links used by CLI, Raycast, and Shortcuts.
enum HikariURLRouter {
    static let scheme = "hikari"

    static func parse(_ url: URL) -> Result<HikariCommand, HikariURLRouteError> {
        guard url.scheme?.lowercased() == scheme else {
            return .failure(.invalidScheme(url.scheme))
        }

        let action = (url.host ?? "").lowercased()
        let pathComponent = url.path
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        switch action {
        case "next":
            return .success(.next)
        case "prev", "previous":
            return .success(.previous)
        case "pause":
            return .success(.pause)
        case "resume", "play":
            return .success(.resume)
        case "toggle":
            return .success(.togglePlayback)
        case "mute":
            return .success(.mute)
        case "unmute":
            return .success(.unmute)
        case "hud":
            return .success(.showHUD)
        case "sync", "sync-icloud":
            return .success(.syncICloud)
        case "clean", "clean-cache":
            return .success(.cleanCache)
        case "diagnostics":
            return .success(.copyDiagnostics)
        case "preset":
            guard !pathComponent.isEmpty else {
                return .failure(.missingArgument("preset"))
            }
            return .success(.preset(name: pathComponent))
        case "wallpaper":
            guard !pathComponent.isEmpty else {
                return .failure(.missingArgument("wallpaper"))
            }
            return .success(.wallpaper(id: pathComponent))
        default:
            return .failure(.unknownCommand(action))
        }
    }

    static func buildURL(for command: HikariCommand) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        switch command {
        case .next: components.host = "next"
        case .previous: components.host = "prev"
        case .pause: components.host = "pause"
        case .resume: components.host = "resume"
        case .togglePlayback: components.host = "toggle"
        case .mute: components.host = "mute"
        case .unmute: components.host = "unmute"
        case .showHUD: components.host = "hud"
        case .syncICloud: components.host = "sync-icloud"
        case .cleanCache: components.host = "clean-cache"
        case .copyDiagnostics: components.host = "diagnostics"
        case .preset(let name):
            components.host = "preset"
            components.path = "/\(name)"
        case .wallpaper(let id):
            components.host = "wallpaper"
            components.path = "/\(id)"
        }
        return components.url
    }
}
