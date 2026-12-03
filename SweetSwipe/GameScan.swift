import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import JavaScriptCore

struct Board: Decodable, Equatable {
    struct Advice: Decodable, Equatable {
        let from: Int
        let to: Int
    }

    let rows: Int
    let cols: Int
    let cells: [Int]
    let advice: Advice?
}

final class GameScan {
    private let imageContext = CIContext(options: [.cacheIntermediates: false])
    private lazy var script: JSContext? = {
        guard let context = JSContext() else { return nil }
        for name in ["engine", "live"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
                  let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            context.evaluateScript(source)
            guard context.exception == nil else { return nil }
        }
        return context
    }()

    private var candidate: Board?
    private var count = 0

    enum Result: Equatable {
        case scanning
        case board(Board)
        case unavailable
    }

    func read(_ sample: CMSampleBuffer) -> Result {
        guard let script else { return .unavailable }
        guard let image = CMSampleBufferGetImageBuffer(sample) else { return .scanning }
        let source = CIImage(cvPixelBuffer: image)
        guard source.extent.width > 0, source.extent.height > source.extent.width else {
            return .scanning
        }

        let width = 320
        let scale = CGFloat(width) / source.extent.width
        let height = Int((source.extent.height * scale).rounded(.down))
        guard height <= 950 else { return .scanning }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let resized = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let bitmap = imageContext.createCGImage(resized, from: bounds) else { return .scanning }

        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
        var bytes = Data(count: width * height * 4)
        let rendered = bytes.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format) else { return false }
            context.draw(bitmap, in: bounds)
            for index in stride(from: 3, to: memory.count, by: 4) {
                memory[index] = 255
            }
            return true
        }
        guard rendered else { return .scanning }

        let result = script.objectForKeyedSubscript("liveScan")?.call(withArguments: [
            bytes.base64EncodedString(), width, height
        ])
        guard let result, !result.isNull, !result.isUndefined,
              let json = result.toString(), let data = json.data(using: .utf8),
              let board = try? JSONDecoder().decode(Board.self, from: data) else {
            candidate = nil
            count = 0
            return .scanning
        }

        if board == candidate {
            count += 1
        } else {
            candidate = board
            count = 1
        }
        return count >= 2 ? .board(board) : .scanning
    }
}
