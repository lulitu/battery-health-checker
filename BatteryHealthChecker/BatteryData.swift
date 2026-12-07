import Foundation
import UIKit

/// 一条电池读数。所有容量单位都是 mAh。
struct BatteryData {
    var designCapacity: Int?          // 设计容量，例如 iPhone 14 Pro 为 3200
    var effectiveMaxCapacity: Int?    // 实际最大容量 / NominalChargeCapacity / MaximumFCC
    var cycleCount: Int?              // 循环次数
    var manufactureDate: String?      // 制造日期（如果日志里有）
    var firstUseDate: String?         // 首次使用日期（如果日志里有）
    var source: String               // 数据来源：自动读取 / 分析日志 / 手动输入

    /// 健康度 = 实际最大容量 / 设计容量 * 100，精确到小数点后两位。
    /// 两个容量都齐了才能算，否则返回 nil。
    var healthPercent: Double? {
        guard let design = designCapacity, design > 0,
              let effective = effectiveMaxCapacity, effective > 0 else { return nil }
        return Double(effective) / Double(design) * 100.0
    }

    var healthText: String {
        guard let h = healthPercent else { return "--.--%" }
        return String(format: "%.2f%%", h)
    }
}

/// iPhone 14 Pro 的设计容量默认值（mAh）。
/// 不同机型不一样：14 Pro 是 3200，14 Pro Max 是 4323，14 是 3279，
/// 15 Pro 是 3274，15 Pro Max 是 4441。用户可以在手动输入里改。
let defaultDesignCapacityFor14Pro = 3200

// MARK: - 方式一：自动读取（iOS 27 上已不可用）
//
// 之前的做法（已删除，因为会闪退）：
// 用 KVC 从 UIDevice 上取私有 key，想偷偷拿到 IOKit 的电池字典
//（eldoogy/PowerData 的 UIDeviceListener 思路）。
// 在 iOS 27 上，UIDevice 已经没有那个私有 key 了，
// 取值会直接抛 Obj-C 的未知 key 异常（Swift 的 do/catch 抓不到），
// App 一打开、一点“重新读取”就闪退。
// 崩溃堆栈指向 BatteryReader.readViaUIDevice 和 ContentView.refresh。
//
// 所以现在：这里不碰任何私有 key，不调取值方法，
// 自动读取直接返回 nil，
// 界面会显示“自动读取在 iOS 27 上不可用”，不会闪退、不会编假数。
// 精确健康度请走下面两条稳的路：
//   方式二：导入分析日志文件（Analytics- 开头那份）
//   方式三：手动输入设计容量和实际最大容量
enum BatteryReader {

    /// 安全版：永远返回 nil，只说明自动读取不可用。
    /// 不做任何 KVC 调用，绝不会触发未知 key 崩溃。
    static func readViaUIDevice() -> BatteryData? {
        return nil
    }

    /// 只用公开 API 读当前电量和充电状态（这部分是苹果允许的）。
    /// 注意：公开 API 只能给出当前电量百分比和充不充电，
    /// 给不出设计容量、实际最大容量和循环次数，所以算不出健康度。
    static func currentLevel() -> (level: Float, state: UIDevice.BatteryState) {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return (UIDevice.current.batteryLevel, UIDevice.current.batteryState)
    }
}
