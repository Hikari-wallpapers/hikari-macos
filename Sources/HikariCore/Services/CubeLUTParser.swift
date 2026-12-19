import CoreImage
import Foundation

/// Parses standard Adobe / Resolve 3D `.cube` LUT files into Core Image `CIColorCube` filters.
enum CubeLUTParser {
    struct LUTData: Sendable {
        let dimension: Int
        let cubeData: Data // Float32 RGBA * dim^3
    }

    static func parse(text: String) -> LUTData? {
        var dimension = 0
        var floats: [Float] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") || line.hasPrefix("DOMAIN_") {
                continue
            }
            if line.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let d = Int(parts[1]), d >= 2 && d <= 65 {
                    dimension = d
                    floats.reserveCapacity(d * d * d * 4)
                }
                continue
            }
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 3,
                  let r = Float(parts[0]),
                  let g = Float(parts[1]),
                  let b = Float(parts[2]) else {
                continue
            }
            floats.append(r)
            floats.append(g)
            floats.append(b)
            floats.append(1.0)
        }

        let expectedCount = dimension * dimension * dimension * 4
        guard dimension >= 2, floats.count == expectedCount else { return nil }
        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        return LUTData(dimension: dimension, cubeData: data)
    }

    static func makeFilter(fromFilePath path: String) -> CIFilter? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8),
              let lut = parse(text: text),
              let filter = CIFilter(name: "CIColorCube") else {
            return nil
        }
        filter.setValue(lut.dimension, forKey: "inputCubeDimension")
        filter.setValue(lut.cubeData, forKey: "inputCubeData")
        return filter
    }
}
