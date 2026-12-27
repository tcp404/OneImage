import Foundation
import ImageShiftCore

struct BatchStatistics {
    let succeeded: Int
    let failed: Int
    let cancelled: Int
    /// Counts only successful files from the most recent batch; retries are not double-counted.
    let originalBytes: Int
    let outputBytes: Int
    let resized: Int
    var savedBytes: Int { originalBytes - outputBytes }
    var summary: String {
        guard succeeded > 0 else { return "本批次没有成功输出，未统计体积变化。" }
        let change = savedBytes >= 0 ? "节省 \(ByteSize.display(savedBytes))" : "增加 \(ByteSize.display(-savedBytes))"
        let percent = originalBytes > 0 ? Double(abs(savedBytes)) / Double(originalBytes) * 100 : 0
        return "最近批次成功项：\(ByteSize.display(originalBytes)) → \(ByteSize.display(outputBytes)) · \(change)（\(String(format: "%.1f", percent))%）· \(resized) 张尺寸变小"
    }
}
