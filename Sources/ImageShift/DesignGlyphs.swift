import SwiftUI

/// Line-art glyphs transcribed from the design稿's SVG sprite (24 × 24 viewBox,
/// 1.65 stroke). SF Symbols renders these as solid shapes, so the few icons the
/// design draws as outlines are drawn here instead.
struct Glyph: View {
    enum Kind {
        case stack      // 标题：叠起来的照片
        case photo      // tab 简介 / 空状态
        case upload     // 拖入区
        case size       // 尺寸与清晰度
        case folder     // 导出与隐私
    }

    let kind: Kind
    var size: CGFloat
    var tint: Color
    var lineWidth: CGFloat = 1.65

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            context.stroke(
                path(scale: scale),
                with: .color(tint),
                style: StrokeStyle(lineWidth: lineWidth * scale, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func path(scale s: CGFloat) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * s, y: y * s)
        }
        func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> CGRect {
            CGRect(x: x * s, y: y * s, width: width * s, height: height * s)
        }

        var path = Path()
        switch kind {
        case .stack:
            path.addRoundedRect(
                in: rounded(6, 3, 15, 15, 4),
                cornerSize: CGSize(width: 4 * s, height: 4 * s)
            )
            // 背面那层只露出左边和下边
            path.move(to: point(3, 7))
            path.addLine(to: point(3, 18))
            path.addQuadCurve(to: point(6, 21), control: point(3, 21))
            path.addLine(to: point(17, 21))
            path.move(to: point(9, 15))
            path.addLine(to: point(12, 11))
            path.addLine(to: point(15, 14))
            path.addLine(to: point(18, 9))
            path.addLine(to: point(21, 14))
            path.addEllipse(in: rounded(10, 7, 2, 2, 1))

        case .photo:
            path.addRoundedRect(
                in: rounded(3, 3, 18, 18, 4),
                cornerSize: CGSize(width: 4 * s, height: 4 * s)
            )
            path.move(to: point(4, 18))
            path.addLine(to: point(9, 13))
            path.addLine(to: point(13, 17))
            path.addLine(to: point(17, 10))
            path.addLine(to: point(21, 16))
            path.addEllipse(in: rounded(7, 7, 3, 3, 1.5))

        case .upload:
            path.move(to: point(12, 16))
            path.addLine(to: point(12, 3))
            path.move(to: point(7, 8))
            path.addLine(to: point(12, 3))
            path.addLine(to: point(17, 8))
            path.move(to: point(4, 14))
            path.addLine(to: point(4, 19))
            path.addQuadCurve(to: point(6, 21), control: point(4, 21))
            path.addLine(to: point(18, 21))
            path.addQuadCurve(to: point(20, 19), control: point(20, 21))
            path.addLine(to: point(20, 14))

        case .folder:
            path.move(to: point(3, 7))
            path.addLine(to: point(3, 5))
            path.addQuadCurve(to: point(5, 3), control: point(3, 3))
            path.addLine(to: point(10, 3))
            path.addLine(to: point(13, 6))
            path.addLine(to: point(19, 6))
            path.addQuadCurve(to: point(21, 8), control: point(21, 6))
            path.addLine(to: point(21, 19))
            path.addQuadCurve(to: point(19, 21), control: point(21, 21))
            path.addLine(to: point(5, 21))
            path.addQuadCurve(to: point(3, 19), control: point(3, 21))
            path.closeSubpath()
            path.move(to: point(3, 7))
            path.addLine(to: point(21, 7))

        case .size:
            path.addRoundedRect(
                in: rounded(3, 3, 18, 18, 3),
                cornerSize: CGSize(width: 3 * s, height: 3 * s)
            )
            path.move(to: point(7, 12))
            path.addLine(to: point(12, 7))
            path.move(to: point(7, 7))
            path.addLine(to: point(12, 7))
            path.addLine(to: point(12, 12))
            path.move(to: point(17, 12))
            path.addLine(to: point(12, 17))
            path.move(to: point(17, 17))
            path.addLine(to: point(12, 17))
            path.addLine(to: point(12, 12))
        }
        return path
    }
}
