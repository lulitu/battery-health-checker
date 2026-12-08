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
        // 有些文件开头带 BOM（\uFEFF），直接按 UTF-8 解会把第一行弄坏，先去掉。
        // 解不出来就按有损 UTF-8 解，宁可丢几个怪字符，也不要整份读不到。
        var text = String(data: data, encoding: .utf8)
            ?? String(decoding: data, as: UTF8.self)
        return parse(text: text)
    }

    /// 直接解析一段粘贴进来的日志文字（LiveContainer 里选不了文件时的备用路）。
    /// 和 parse(data:) 用同一套找字段的逻辑：每行找 "{" 到 "}" 再解析，
    /// 所以只粘贴几行跟电池有关的内容也能算。
    static func parse(text: String) -> BatteryData? {
        var text = text
        // 文件开头可能带 BOM（\uFEFF），先去掉，不然第一行会解析失败。
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        var flat: [String: Any] = [:]
        var manufactureDate: String? = nil
        var firstUseDate: String? = nil

        // 整份文件如果就是一个 JSON 对象（没有换行），先整份解析一次。
        let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if whole.hasPrefix("{"),
           let wholeData = whole.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: wholeData) as? [String: Any] {
            flatten(obj, into: &flat)
        }

        // 再按行解析（NDJSON，每行一个 JSON）。
        // 行首可能有空格，行尾可能是 \r\n；有些行前面还有日志前缀，
        // 所以从第一个 "{" 截到最后一个 "}" 再解析。
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard let start = trimmed.firstIndex(of: "{"),
                  let end = trimmed.lastIndex(of: "}") , start <= end else { continue }
            let jsonText = String(trimmed[start...end])
            guard let lineData = jsonText.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }
            flatten(obj, into: &flat)
        }

        let design = intValue(flat, keys: ["DesignCapacity", "designCapacity", "DesignMaxCapacity"])
        // 优先用 NominalChargeCapacity，其次 MaximumFCC，再次 AppleRawMaxCapacity
        let effective = intValue(flat, keys: ["NominalChargeCapacity", "MaximumFCC", "AppleRawMaxCapacity", "FullAvailableCapacity", "MaximumCapacity", "CurrentMaxCapacity", "maximumFCC"])
        let cycles = intValue(flat, keys: ["CycleCount", "cycleCount", "BatteryCycleCount", "Cycle_Count"])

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
