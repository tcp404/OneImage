import SwiftUI
import ImageShiftCore

struct ComparisonRequest: Identifiable {
    let id = UUID()
    let source: URL
    let output: URL?
    let settings: ConversionSettings
}

private struct ComparisonPair: @unchecked Sendable {
    let original: CGImage
    let converted: CGImage
    let originalBytes: Int
    let convertedBytes: Int
    let originalWidth: Int
    let originalHeight: Int
    let width: Int
    let height: Int
}

@MainActor
struct ComparisonView: View {
    let request: ComparisonRequest
    @Environment(\.dismiss) private var dismiss
    @State private var pair: ComparisonPair?
    @State private var error: String?
    @State private var zoom = 1.0

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("转换前后对比").font(.headline)
                    Text(request.source.lastPathComponent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if pair != nil {
                    Text("缩放").font(.caption)
                    Slider(value: $zoom, in: 1...4).frame(width: 100)
                    Text("\(Int(zoom * 100))%").font(.caption.monospacedDigit()).frame(width: 42)
                    Button("适应窗口") { zoom = 1 }.font(.caption)
                }
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let pair {
                HStack(spacing: 14) {
                    imagePane(pair.original, title: "原图", bytes: pair.originalBytes,
                              dimensions: "\(pair.originalWidth) × \(pair.originalHeight)")
                    imagePane(pair.converted, title: request.output == nil ? "试转换结果（未保存）" : "已保存输出", bytes: pair.convertedBytes,
                              dimensions: "\(pair.width) × \(pair.height)")
                }.frame(maxHeight: .infinity)
                let delta = pair.originalBytes - pair.convertedBytes
                Text("\(delta >= 0 ? "节省" : "增加") \(ByteSize.display(abs(delta))) · \(pair.width < pair.originalWidth || pair.height < pair.originalHeight ? "输出尺寸变小" : "输出尺寸未减小")")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                    Text(error).font(.callout).textSelection(.enabled)
                    Text("没有生成或修改图片文件。请关闭预览后调整设置。").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView(request.output == nil ? "正在使用当前设置试转换…" : "正在读取原图和输出…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text("对比使用实际编码结果，不预测体积。显示图像最长边最多2048像素；缩放百分比相对预览画布，不是原始像素1:1。原图显示也采用SDR。")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(width: 800, height: 620).preferredColorScheme(.light)
        .task(id: request.id) { await load() }
    }
    private func imagePane(_ image: CGImage, title: String, bytes: Int, dimensions: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium))
            Text("\(ByteSize.display(bytes)) · \(dimensions)").font(.caption).foregroundStyle(.secondary)
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .frame(width: geometry.size.width * zoom, height: geometry.size.height * zoom)
                        .background {
                            Canvas { context, size in
                                let cell: CGFloat = 12
                                for row in 0..<Int(ceil(size.height / cell)) {
                                    for column in 0..<Int(ceil(size.width / cell)) where (row + column) % 2 == 0 {
                                        context.fill(Path(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)), with: .color(.gray.opacity(0.12)))
                                    }
                                }
                            }.background(Color.white)
                        }
                }.background(Color.gray.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }.frame(maxWidth: .infinity)
    }
    private func load() async {
        let request = self.request
        let worker = Task.detached(priority: .userInitiated) { () throws -> ComparisonPair in
            let originalInfo = try ConversionEngine.inspect(request.source)
            let original = try ConversionEngine.previewImage(request.source)
            let data: Data, width: Int, height: Int
            if let output = request.output {
                let info = try ConversionEngine.inspect(output)
                data = try Data(contentsOf: output)
                width = info.width; height = info.height
            } else {
                let prepared = try ConversionEngine.prepare(request.source, settings: request.settings)
                data = prepared.data; width = prepared.width; height = prepared.height
            }
            let converted = try ConversionEngine.previewImage(data)
            try Task.checkCancellation()
            return ComparisonPair(original: original, converted: converted, originalBytes: originalInfo.byteCount,
                                  convertedBytes: data.count, originalWidth: originalInfo.width, originalHeight: originalInfo.height,
                                  width: width, height: height)
        }
        do {
            let value = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            pair = value
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
