import Foundation

/// 解析 iOS 分析日志文件（Analytics-*.ips.ca.synced）。
///
/// 文件是每行一个 JSON（NDJSON）。电池数据藏在里面的
/// "MaximumFCC" / "NominalChargeCapacity" / "CycleCount" / "DesignCapacity"
/// 这些字段里，不同 iOS 版本字段名和嵌套位置不一样，所以解析时
/// 把每一行 JSON 递归摊平，统一找这些 key。
/// 健康度 = NominalChargeCapacity（或 MaximumFCC）/ DesignCapacity * 100。
enum AnalyticsParser {

    static func parse(data: Data) -> BatteryData? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        var flat: [String: Any] = [:]
        var manufactureDate: String? = nil
        var firstUseDate: String? = nil

        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("{"),
                  let lineData = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }
            flatten(obj, into: &flat)
        }

        let design = intValue(flat, keys: ["DesignCapacity"])
        // 优先用 NominalChargeCapacity，其次 MaximumFCC，再次 AppleRawMaxCapacity
        let effective = intValue(flat, keys: ["NominalChargeCapacity", "MaximumFCC", "AppleRawMaxCapacity", "FullAvailableCapacity"])
        let cycles = intValue(flat, keys: ["CycleCount"])

        // 有些日志里日期是时间戳数字，这里只取字符串形式的
        manufactureDate = stringValue(flat, keys: ["ManufactureDate"])
        firstUseDate = stringValue(flat, keys: ["FirstUseDate"])

        guard design != nil || effective != nil || cycles != nil else { return nil }

        return BatteryData(
            designCapacity: design,
            effectiveMaxCapacity: effective,
            cycleCount: cycles,
            manufactureDate: manufactureDate,
            firstUseDate: firstUseDate,
            source: "分析日志"
        )
    }

    private static func flatten(_ dict: [String: Any], into out: inout [String: Any]) {
        for (k, v) in dict {
            // 后面的行会覆盖前面的行，取最新的值
            out[k] = v
            if let sub = v as? [String: Any] {
                flatten(sub, into: &out)
            } else if let arr = v as? [[String: Any]] {
                for item in arr { flatten(item, into: &out) }
            } else if let arr = v as? [Any] {
                for item in arr {
                    if let sub = item as? [String: Any] { flatten(sub, into: &out) }
                }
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
            if let s = dict[k] as? String, !s.isEmpty { return s }
        }
        return nil
    }
}
