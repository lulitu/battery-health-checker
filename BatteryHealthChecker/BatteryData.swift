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

// MARK: - 方式一：尝试从 UIDevice 内部读 IOKit 数据（PowerData 的思路）
//
// 说明（请诚实地告诉用户）：
// iOS 没有公开的 API 能直接给出“精确到小数点后两位”的电池健康度。
// 系统设置里只显示整数。网上 App Store 里的电池 App 用的办法，
// 是从 UIDevice 内部偷偷取 IOKit 那份电池字典（eldoogy/PowerData 的
// UIDeviceListener 思路）：不直接调私有 IOKit 接口，而是用 KVC
// 从 UIDevice 对象上把那份字典取出来，再从里面找 DesignCapacity、
// NominalChargeCapacity / AppleRawMaxCapacity、CycleCount。
// 这个办法在旧 iOS 上能用，但在 iOS 26 / 27 上苹果收得越来越紧，
// 很可能取不到。所以代码里做了三层兜底：取不到就显示“自动读取失败”，
// 请用户用第二种办法（导入分析日志），那条路最稳。
enum BatteryReader {

    static func readViaUIDevice() -> BatteryData? {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let device = UIDevice.current

        // 试几个可能藏着电池字典的 KVC 路径，哪个取到算哪个。
        // 这些 key 在不同 iOS 版本上名字会变，取不到是正常的。
        let candidateKeys = ["_powerSource", "_battery", "battery", "_batteryInfo"]
        var dict: [String: Any]? = nil
        for key in candidateKeys {
            if let d = device.value(forKey: key) as? [String: Any] {
                dict = d
                break
            }
            // 有些版本里 value(forKey:) 会抛异常，用 KVC 的方式再试一次
            if let d = tryKVC(device, key: key) {
                dict = d
                break
            }
        }

        // 再试：从 UIDevice 的 _batteryData / IOKit 字典里找嵌套的 BatteryData
        if dict == nil {
            dict = tryKVC(device, key: "_batteryData")
        }

        guard let d = dict else { return nil }

        // 把嵌套字典也摊平，统一找
        var flat: [String: Any] = [:]
        flatten(d, into: &flat)

        let design = intValue(flat, keys: ["DesignCapacity", "designCapacity"])
        let effective = intValue(flat, keys: ["NominalChargeCapacity", "AppleRawMaxCapacity", "MaximumFCC", "MaxCapacity"])
        let cycles = intValue(flat, keys: ["CycleCount", "cycleCount"])

        // 至少要有一个容量数字才算读到了，否则当作失败
        guard design != nil || effective != nil else { return nil }

        return BatteryData(
            designCapacity: design,
            effectiveMaxCapacity: effective,
            cycleCount: cycles,
            manufactureDate: stringValue(flat, keys: ["ManufactureDate"]),
            firstUseDate: stringValue(flat, keys: ["FirstUseDate"]),
            source: "自动读取"
        )
    }

    private static func tryKVC(_ device: UIDevice, key: String) -> [String: Any]? {
        // value(forKey:) 对私有 key 可能抛 NSUnknownKeyException，用 Obj-C 运行时防护一下。
        // 这里用最简单的安全写法：先判断 responds，再取。
        guard device.responds(to: NSSelectorFromString(key)) else { return nil }
        return device.value(forKey: key) as? [String: Any]
    }

    private static func flatten(_ dict: [String: Any], into out: inout [String: Any]) {
        for (k, v) in dict {
            out[k] = v
            if let sub = v as? [String: Any] {
                flatten(sub, into: &out)
            }
        }
    }

    private static func intValue(_ dict: [String: Any], keys: [String]) -> Int? {
        for k in keys {
            if let n = dict[k] as? Int { return n }
            if let n = dict[k] as? NSNumber { return n.intValue }
            if let s = dict[k] as? String, let n = Int(s) { return n }
            if let d = dict[k] as? Double { return Int(d) }
        }
        return nil
    }

    private static func stringValue(_ dict: [String: Any], keys: [String]) -> String? {
        for k in keys {
            if let s = dict[k] as? String { return s }
        }
        return nil
    }
}
