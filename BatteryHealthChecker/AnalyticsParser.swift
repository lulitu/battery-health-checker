import Foundation

/// 解析 iOS 分析日志文件（Analytics-*.ips.ca.synced）。
///
/// 文件是每行一个 JSON（NDJSON），31 MB 的那份有 5 万多行。
/// 电池数据藏在里面的字段里，不同 iOS 版本字段名和嵌套位置不一样，
/// 所以解析时把每一行 JSON 递归摊平，统一找这些 key。
///
/// iOS 27 的实测日志（Analytics-2026-12-08-080011，50052 行，30 MB）：
/// 只有 3 行有电池数据，而且每个电池字段前面都带 "last_value_" 前缀，
/// 比如 last_value_NominalChargeCapacity、last_value_CycleCount。
/// 旧解析器只认不带前缀的原名，所以一个字段都找不到、返回 nil，
/// 主页永远不更新。修复：摊平字段时同时存一份去掉 "last_value_"
/// 前缀的 key，取值时也试 "last_value_" + 原名。
/// 那份实测日志的数：Nominal 3033、AppleRaw 3123、MaximumFCC 3347、
/// CycleCount 256、系统 MaximumCapacityPercent 96。
/// 健康度 = NominalChargeCapacity / DesignCapacity * 100（3033/3200=94.78%）。
/// 注意：MaximumFCC 是 3347，比设计容量 3200 还大，拿它当分子会算出
/// 104% 以上，所以绝对不能拿 MaximumFCC 当分子；优先 Nominal，
/// 其次 AppleRawMaxCapacity。
///
/// 性能注意：不要对 31 MB 文件的每一行都做 JSON 解析，
/// 那样在主线程要卡几十秒，像点了没反应。
/// 这里先只解析带电池关键词的行，找到设计容量、实际容量、循环次数
/// 三个全齐了就立刻停，不再往后翻；只有快查一路没找到时，
/// 才兜底全量扫一遍。调用方（ContentView）还要把读文件和解析
/// 都放后台线程，主线程只负责显示“正在读取…”。
enum AnalyticsParser {

    /// 一次解析的诊断：找到了哪些电池字段、扫了多少行。
    /// 解析失败时拿这个告诉用户到底缺了什么，而不是只说“没找到”。
    struct Diagnostic {
        var linesScanned: Int = 0
        var linesWithBatteryKeywords: Int = 0
        var linesParsed: Int = 0
        var foundDesign: Bool = false
        var foundEffective: Bool = false
        var foundCycles: Bool = false

        var foundAnyBatteryField: Bool { foundDesign || foundEffective || foundCycles }

        /// 中文原因，给界面直接显示用。
        var reason: String {
            if !foundAnyBatteryField {
                return "这份日志里一个电池字段都没找到（没看到 MaximumFCC、NominalChargeCapacity、CycleCount 这些字）。"
            }
            var found: [String] = []
            var missing: [String] = []
            if foundEffective { found.append("实际容量") } else { missing.append("实际容量（NominalChargeCapacity / AppleRawMaxCapacity）") }
            if foundDesign { found.append("设计容量") } else { missing.append("设计容量（DesignCapacity）") }
            if foundCycles { found.append("循环次数") } else { missing.append("循环次数（CycleCount）") }
            if missing.isEmpty {
                return "电池字段都找到了，但还是算不出健康度。"
            }
            return "只找到了\(found.isEmpty ? "一部分" : found.joined(separator: "、"))，还缺\(missing.joined(separator: "、"))。"
        }
    }

    /// 电池关键词（全小写，匹配时不区分大小写）。
    /// 快查只解析带这些词的行；"fcc" 单独出现也算，宁可多解析几行。
    private static let batteryKeywords = [
        "maximumfcc", "nominalchargecapacity", "cyclecount", "designcapacity",
        "applerawmaxcapacity", "batterymaximumfcc", "maxcapacity", "nominalcapacity",
        "fullavailablecapacity", "currentmaxcapacity", "batterycyclecount",
        "manufacturedate", "firstusedate", "fcc"
    ]

    // 字段名（全小写，匹配时不区分大小写，iOS 27 可能换大小写或别名）。
    // 注意：effective 里没有 MaximumFCC / FCC——实测日志里 MaximumFCC
    // 是 3347，比设计容量 3200 还大，拿它当分子会算出 104% 以上，
    // 所以只认 NominalChargeCapacity 和 AppleRawMaxCapacity 这类真容量。
    private static let designKeys: Set<String> = [
        "designcapacity", "designmaxcapacity", "designcapacity_mah"
    ]
    private static let effectiveKeys: Set<String> = [
        "nominalchargecapacity", "applerawmaxcapacity",
        "fullavailablecapacity", "maximumcapacity", "currentmaxcapacity",
        "batterymaximumfcc", "maxcapacity", "nominalcapacity"
    ]
    private static let cyclesKeys: Set<String> = [
        "cyclecount", "batterycyclecount", "cycle_count", "cyclecountvalue"
    ]

    static func parse(data: Data) -> BatteryData? {
        let text = String(data: data, encoding: .utf8)
            ?? String(decoding: data, as: UTF8.self)
        return parse(text: text)
    }

    static func parse(text: String) -> BatteryData? {
        parseWithDiagnostic(text: text).data
    }

    /// 带诊断的解析：返回数据的同时告诉调用方找到了哪些字段。
    static func parseWithDiagnostic(data: Data) -> (data: BatteryData?, diagnostic: Diagnostic) {
        let text = String(data: data, encoding: .utf8)
            ?? String(decoding: data, as: UTF8.self)
        return parseWithDiagnostic(text: text)
    }

    static func parseWithDiagnostic(text rawText: String) -> (data: BatteryData?, diagnostic: Diagnostic) {
        var text = rawText
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var diagnostic = Diagnostic()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, diagnostic)
        }
        var flat: [String: Any] = [:]

        // 整份内容如果就是一个 JSON 对象（粘贴过来的单行内容，没有换行），先整份解析一次。
        // 31 MB 的 NDJSON 文件不要走这一步：整份解析注定失败，白白浪费时间。
        if !text.contains("\n") {
            let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if whole.hasPrefix("{"),
               let wholeData = whole.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: wholeData) as? [String: Any] {
                diagnostic.linesParsed += 1
                noteBatteryKeys(in: obj, diagnostic: &diagnostic)
                flatten(obj, into: &flat)
            }
            if diagnostic.foundEffective && diagnostic.foundCycles {
                return (buildBatteryData(flat: flat), diagnostic)
            }
        }

        // 快查：只解析带电池关键词的行，找到实际容量和循环次数就立刻停。
        // 设计容量不用等：日志里一般没有 DesignCapacity，
        // 调用方会按 iPhone 14 Pro 默认 3200 mAh 补上。
        scanLines(text, into: &flat, onlyKeywordLines: true, diagnostic: &diagnostic)
        if diagnostic.foundAnyBatteryField {
            if let result = buildBatteryData(
                flat: flat,
                manufactureDate: stringValue(flat, keys: ["ManufactureDate"]),
                firstUseDate: stringValue(flat, keys: ["FirstUseDate"])
            ) {
                return (result, diagnostic)
            }
        }

        // 兜底：快查没找到任何电池字段时，全量扫一遍
        // （字段名可能是没见过的别名），找到实际容量和循环次数就立刻停，
        // 不把剩下的几万行翻完。
        if !diagnostic.foundAnyBatteryField {
            scanLines(text, into: &flat, onlyKeywordLines: false, diagnostic: &diagnostic)
        }
        return (
            buildBatteryData(
                flat: flat,
                manufactureDate: stringValue(flat, keys: ["ManufactureDate"]),
                firstUseDate: stringValue(flat, keys: ["FirstUseDate"])
            ),
            diagnostic
        )
    }

    /// 只看诊断：告诉用户这份日志到底有没有电池字段。
    static func diagnose(text: String) -> Diagnostic {
        parseWithDiagnostic(text: text).diagnostic
    }

    static func diagnose(data: Data) -> Diagnostic {
        parseWithDiagnostic(data: data).diagnostic
    }

    // MARK: - 按行扫描

    /// 按行扫一遍。onlyKeywordLines 为 true 时只解析带电池关键词的行；
    /// 为 false 时全量解析。实际容量和循环次数都齐了就立刻停
    /// （设计容量日志里一般没有，调用方会按 3200 默认补上）。
    private static func scanLines(_ text: String, into flat: inout [String: Any], onlyKeywordLines: Bool, diagnostic: inout Diagnostic) {
        for rawLine in text.components(separatedBy: .newlines) {
            if diagnostic.foundEffective && diagnostic.foundCycles {
                return
            }
            diagnostic.linesScanned += 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard let start = trimmed.firstIndex(of: "{"),
                  let end = trimmed.lastIndex(of: "}"), start <= end else { continue }
            if onlyKeywordLines {
                let lower = trimmed.lowercased()
                guard batteryKeywords.contains(where: { lower.contains($0) }) else { continue }
                diagnostic.linesWithBatteryKeywords += 1
            }
            let jsonText = String(trimmed[start...end])
            guard let lineData = jsonText.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }
            diagnostic.linesParsed += 1
            noteBatteryKeys(in: obj, diagnostic: &diagnostic)
            flatten(obj, into: &flat)
        }
    }

    /// iOS 27 日志的电池字段前面都带 "last_value_" 前缀，
    /// 比如 last_value_NominalChargeCapacity。
    /// 去掉这个前缀（不区分大小写），后面的匹配才能认出来。
    private static func strippedKey(_ key: String) -> String {
        let lower = key.lowercased()
        if lower.hasPrefix("last_value_") {
            return String(key.dropFirst("last_value_".count))
        }
        return key
    }

    /// 在一个 JSON 值里递归找电池字段名，只记“找到没找到”，不取值。
    private static func noteBatteryKeys(in value: Any, diagnostic: inout Diagnostic) {
        if let dict = value as? [String: Any] {
            for (k, v) in dict {
                let lk = strippedKey(k).lowercased()
                if designKeys.contains(lk) { diagnostic.foundDesign = true }
                if effectiveKeys.contains(lk) { diagnostic.foundEffective = true }
                if cyclesKeys.contains(lk) { diagnostic.foundCycles = true }
                noteBatteryKeys(in: v, diagnostic: &diagnostic)
            }
        } else if let arr = value as? [Any] {
            for item in arr { noteBatteryKeys(in: item, diagnostic: &diagnostic) }
        }
    }

    private static func buildBatteryData(flat: [String: Any], manufactureDate: String? = nil, firstUseDate: String? = nil) -> BatteryData? {
        let design = intValue(flat, keys: ["DesignCapacity", "designCapacity", "DesignMaxCapacity", "DesignCapacity_mAh"])
        // 优先用 NominalChargeCapacity，其次 AppleRawMaxCapacity。
        // 绝对不要用 MaximumFCC：实测日志里它是 3347，比设计容量 3200 还大，
        // 拿它当分子会算出 104% 以上，是错的。
        let effective = intValue(flat, keys: ["NominalChargeCapacity", "AppleRawMaxCapacity", "FullAvailableCapacity", "MaximumCapacity", "CurrentMaxCapacity", "BatteryMaximumFCC", "MaxCapacity", "NominalCapacity"])
        let cycles = intValue(flat, keys: ["CycleCount", "cycleCount", "BatteryCycleCount", "Cycle_Count", "CycleCountValue"])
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
            // iOS 27 前缀：last_value_NominalChargeCapacity 这样带前缀的 key，
            // 同时存一份去掉前缀的，这样取值时按原名就能找到。
            let stripped = strippedKey(k)
            if stripped != k {
                out[stripped] = v
            }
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

    private static func intFrom(_ value: Any) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String, let n = Int(s) { return n }
        if let d = value as? Double { return Int(d) }
        return nil
    }

    /// 先按原样找，再按小写找一遍（iOS 27 字段名大小写可能不一样），
    /// 最后再试 "last_value_" + 原名（iOS 27 日志的电池字段都带这个前缀）。
    private static func intValue(_ dict: [String: Any], keys: [String]) -> Int? {
        for k in keys {
            if let v = dict[k], let n = intFrom(v) { return n }
        }
        let lowerKeys = Set(keys.map { $0.lowercased() })
        for (k, v) in dict where lowerKeys.contains(k.lowercased()) {
            if let n = intFrom(v) { return n }
        }
        let prefixedKeys = Set(keys.map { "last_value_" + $0.lowercased() })
        for (k, v) in dict where prefixedKeys.contains(k.lowercased()) {
            if let n = intFrom(v) { return n }
        }
        return nil
    }

    private static func stringValue(_ dict: [String: Any], keys: [String]) -> String? {
        for k in keys {
            if let s = dict[k] as? String, !s.isEmpty { return s }
        }
        let lowerKeys = Set(keys.map { $0.lowercased() })
        for (k, v) in dict where lowerKeys.contains(k.lowercased()) {
            if let s = v as? String, !s.isEmpty { return s }
        }
        let prefixedKeys = Set(keys.map { "last_value_" + $0.lowercased() })
        for (k, v) in dict where prefixedKeys.contains(k.lowercased()) {
            if let s = v as? String, !s.isEmpty { return s }
        }
        return nil
    }
}
