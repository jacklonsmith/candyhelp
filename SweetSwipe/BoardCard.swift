import CoreMedia
import CoreVideo
import UIKit

enum BoardCard {
    static let width = 480
    static let height = 320
    private static let ink = UIColor(red: 24/255, green: 20/255, blue: 39/255, alpha: 1)
    private static let accent = UIColor(red: 255/255, green: 231/255, blue: 145/255, alpha: 1)
    private static let pink = UIColor(red: 245/255, green: 175/255, blue: 230/255, alpha: 1)
    private static let palette: [UIColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen,
                                             .systemBlue, .systemPurple, .white]

    static func make(_ result: GameScan.Result) -> CMSampleBuffer? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: width, height: height)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            ink.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            switch result {
            case .board(let board):
                draw(board)
            case .scanning:
                text("Sweet Swipe", x: 32, y: 107, size: 44, color: pink)
                text("Looking for the board…", x: 32, y: 174, size: 27, color: .white)
            case .unavailable:
                text("Sweet Swipe", x: 32, y: 107, size: 44, color: pink)
                text("Board scanner unavailable", x: 32, y: 174, size: 27, color: .white)
            }
        }
        return frame(image)
    }

    private static func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, color: UIColor) {
        (value as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color
        ])
    }

    private static func draw(_ board: Board) {
        let pitch = min(274 / CGFloat(board.rows), 274 / CGFloat(board.cols))
        let x = 14 + (276 - CGFloat(board.cols) * pitch) / 2
        let y = 22 + (276 - CGFloat(board.rows) * pitch) / 2
        let inset = pitch * 0.08
        func rect(_ index: Int) -> CGRect {
            let row = CGFloat(index / board.cols), col = CGFloat(index % board.cols)
            return CGRect(x: x + col * pitch, y: y + row * pitch, width: pitch, height: pitch)
                .insetBy(dx: inset, dy: inset)
        }

        for (index, color) in board.cells.enumerated() {
            let rect = rect(index)
            UIColor(white: 1, alpha: 0.085).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: pitch * 0.12).fill()
            guard color >= 0, color < palette.count else { continue }
            palette[color].setFill()
            let bounds = rect.insetBy(dx: pitch * 0.13, dy: pitch * 0.13)
            if color == 6 {
                UIBezierPath(ovalIn: bounds).fill()
                ink.setFill()
                UIBezierPath(ovalIn: bounds.insetBy(dx: pitch * 0.13, dy: pitch * 0.13)).fill()
            } else {
                UIBezierPath(roundedRect: bounds, cornerRadius: pitch * 0.18).fill()
            }
        }

        text("Next swipe", x: 309, y: 54, size: 22, color: pink)
        guard let advice = board.advice else {
            text("No clear", x: 309, y: 110, size: 23, color: .white)
            text("move found", x: 309, y: 143, size: 23, color: .white)
            return
        }

        adviceText(advice, cols: board.cols)
        let source = rect(advice.from), target = rect(advice.to)
        let dx = target.midX - source.midX, dy = target.midY - source.midY
        let length = hypot(dx, dy)
        guard length > 0 else { return }
        let vx = dx / length, vy = dy / length
        let tip = CGPoint(x: target.midX + vx * pitch * 0.22, y: target.midY + vy * pitch * 0.22)
        let base = CGPoint(x: tip.x - vx * pitch * 0.35, y: tip.y - vy * pitch * 0.35)
        let shoulder = pitch * 0.23
        let line = UIBezierPath()
        line.move(to: CGPoint(x: source.midX, y: source.midY))
        line.addLine(to: base)
        line.lineCapStyle = .round
        line.lineWidth = pitch * 0.28
        ink.setStroke()
        line.stroke()
        line.lineWidth = pitch * 0.16
        accent.setStroke()
        line.stroke()

        let arrowhead = UIBezierPath()
        arrowhead.move(to: tip)
        arrowhead.addLine(to: CGPoint(x: base.x - vy * shoulder, y: base.y + vx * shoulder))
        arrowhead.addLine(to: CGPoint(x: base.x + vy * shoulder, y: base.y - vx * shoulder))
        arrowhead.close()
        accent.setFill()
        arrowhead.fill()
    }

    private static func adviceText(_ advice: Board.Advice, cols: Int) {
        let delta = advice.to - advice.from
        let direction = delta == cols ? "Down" : delta == -cols ? "Up" : delta > 0 ? "Right" : "Left"
        text(direction, x: 309, y: 91, size: 38, color: accent)
        text("Row \(advice.from / cols + 1)", x: 309, y: 154, size: 26, color: .white)
        text("Col \(advice.from % cols + 1)", x: 309, y: 190, size: 26, color: .white)
    }

    private static func frame(_ image: UIImage) -> CMSampleBuffer? {
        guard let bitmap = image.cgImage else { return nil }
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        var buffer: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                  attrs as CFDictionary, &buffer) == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: flags)
        context?.draw(bitmap, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard context != nil else { return nil }

        var description: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                                                          formatDescriptionOut: &description) == 0,
              let description else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 5),
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                                                             formatDescription: description, sampleTiming: &timing,
                                                             sampleBufferOut: &sample)
        return status == 0 ? sample : nil
    }
}
