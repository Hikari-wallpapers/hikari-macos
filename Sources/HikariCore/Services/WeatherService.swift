import Foundation

struct WeatherSnapshot: Equatable, Sendable {
    var temperatureC: Double
    var weatherCode: Int

    var symbolName: String {
        switch weatherCode {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "snowflake"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var formattedTemp: String {
        "\(Int(temperatureC.rounded()))°C"
    }
}

/// Zero-API-key lightweight weather service powered by Open-Meteo (30-min cache).
@MainActor
final class WeatherService: ObservableObject {
    @Published private(set) var current: WeatherSnapshot?
    private var lastFetch: Date = .distantPast

    func refreshIfNeeded(latitude: Double, longitude: Double) {
        guard Date().timeIntervalSince(lastFetch) > 1800 else { return }
        lastFetch = Date()
        let urlStr = String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,weather_code",
            latitude, longitude
        )
        guard let url = URL(string: urlStr) else { return }

        Task { [weak self] in
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cur = json["current"] as? [String: Any],
                  let temp = cur["temperature_2m"] as? Double,
                  let code = cur["weather_code"] as? Int else {
                return
            }
            self?.current = WeatherSnapshot(temperatureC: temp, weatherCode: code)
        }
    }

    /// Resolves a city name into (latitude, longitude, displayName) using Open-Meteo Geocoding API.
    static func searchCity(_ query: String) async -> (lat: Double, lon: Double, name: String)? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=1&format=json") else {
            return nil
        }
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let first = results.first,
              let lat = first["latitude"] as? Double,
              let lon = first["longitude"] as? Double else {
            return nil
        }
        let name = (first["name"] as? String) ?? trimmed
        return (lat, lon, name)
    }
}
