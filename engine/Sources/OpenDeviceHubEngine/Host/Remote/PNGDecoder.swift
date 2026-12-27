import CZlib
import Foundation

/// Reads the PNGs x86Sim writes where there is no ImageIO: 8 bits a channel, RGB or RGBA, not
/// interlaced. Anything else is refused.
enum PNGDecoder {
    static func decode(_ png: Data) throws -> ScreenFrame {
        let bytes = [UInt8](png)
        func number(at index: Int) -> Int {
            bytes[index..<(index + 4)].reduce(0) { $0 << 8 | Int($1) }
        }
        func invalid(_ reason: String) -> EngineError {
            .privateCall(symbol: "PNGDecoder", message: "the screenshot is not a PNG this reads: \(reason)")
        }
        guard bytes.count > 33, bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else {
            throw invalid("no signature")
        }
        let width = number(at: 16), height = number(at: 20)
        let channels = [2: 3, 6: 4][bytes[25]] ?? 0
        guard bytes[24] == 8, channels > 0, bytes[28] == 0, (1...16384).contains(width), (1...16384).contains(height) else {
            throw invalid("\(width)x\(height), depth \(bytes[24]), colour type \(bytes[25]), interlace \(bytes[28])")
        }

        var compressed: [UInt8] = []
        var offset = 8
        while offset + 12 <= bytes.count {
            let length = number(at: offset)
            guard length <= bytes.count - offset - 12 else { throw invalid("a cut off chunk") }
            if bytes[(offset + 4)..<(offset + 8)].elementsEqual("IDAT".utf8) {
                compressed += bytes[(offset + 8)..<(offset + 8 + length)]
            }
            offset += 12 + length
        }

        let stride = width * channels
        var rows = [UInt8](repeating: 0, count: (stride + 1) * height)
        var size = uLong(rows.count)
        let expected = size
        guard uncompress(&rows, &size, compressed, uLong(compressed.count)) == Z_OK, size == expected else {
            throw invalid("damaged pixels")
        }

        var pixels = [UInt32](repeating: 0, count: width * height)
        try rows.withUnsafeMutableBufferPointer { rows in
            for y in 0..<height {
                let start = y * (stride + 1) + 1
                let above = start - (stride + 1)
                let filter = rows[start - 1]
                guard filter <= 4 else { throw invalid("filter \(filter)") }
                for x in 0..<stride where filter != 0 {
                    let left = x >= channels ? Int(rows[start + x - channels]) : 0
                    let up = y > 0 ? Int(rows[above + x]) : 0
                    let predicted: Int
                    switch filter {
                    case 1: predicted = left
                    case 2: predicted = up
                    case 3: predicted = (left + up) / 2
                    default:
                        let corner = y > 0 && x >= channels ? Int(rows[above + x - channels]) : 0
                        let estimate = left + up - corner
                        let toLeft = abs(estimate - left), toUp = abs(estimate - up), toCorner = abs(estimate - corner)
                        predicted = toLeft <= toUp && toLeft <= toCorner ? left : toUp <= toCorner ? up : corner
                    }
                    rows[start + x] &+= UInt8(truncatingIfNeeded: predicted)
                }
                for x in 0..<width {
                    let pixel = start + x * channels
                    pixels[y * width + x] = UInt32(rows[pixel]) | UInt32(rows[pixel + 1]) << 8 | UInt32(rows[pixel + 2]) << 16
                }
            }
        }
        return ScreenFrame(width: width, height: height, pixels: pixels)
    }
}

#if !canImport(ImageIO)
extension ScreenFrame {
    init(png: Data) throws {
        self = try PNGDecoder.decode(png)
    }
}
#endif
