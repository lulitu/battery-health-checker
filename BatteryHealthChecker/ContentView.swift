import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var battery: BatteryData? = nil
    @State private var message: String = "自动读取在 iOS 27 上不可用，请导入分析日志文件或手动输入，那两条路最稳。"
    @State private var showFilePicker = false
    @State private var showManual = false
    @State private var manualDesign = "3200"
    @State private var manualEffective = ""
    @State private var batteryLevel: Float = -1
    @State private var batteryState: UIDevice.BatteryState = .unknown

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    // ===== 最上面：iPhone 14 Pro 的图 + 机型名 + 大数字 =====
                    VStack(spacing: 10) {
                        // 14 Pro 的样子：手绘的手机轮廓，上面是灵动岛（那个药丸）
                        iPhone14ProImage()
                        Text("iPhone 14 Pro")
                            .font(.title3)
                            .bold()
                        // 大数字：健康度，精确到小数点后两位
                        Text(battery?.healthText ?? "--.--%")
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .foregroundColor(healthColor(for: battery))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text("系统只显示整数（比如 96%），这里精确到小数点后两位")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(16)
                    .padding(.top, 8)

                    // ===== 详情：四张小卡片 =====
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        infoCard(title: "设计容量", value: mAhText(battery?.designCapacity), unit: "mAh")
                        infoCard(title: "实际最大容量", value: mAhText(battery?.effectiveMaxCapacity), unit: "mAh")
                        infoCard(title: "循环次数", value: battery?.cycleCount.map { "\($0)" } ?? "—", unit: "次")
                        infoCard(title: "当前电量", value: batteryLevelText, unit: chargingText)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        row(title: "数据来源", value: battery?.source ?? "还没有读到数据")
                        row(title: "制造日期", value: battery?.manufactureDate ?? "—")
                        row(title: "首次使用", value: battery?.firstUseDate ?? "—")
                        row(title: "机型参考", value: "iPhone 14 Pro 设计容量默认 3200 mAh")
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    VStack(spacing: 10) {
                        Button("重新读取") { refresh() }
                            .buttonStyle(.borderedProminent)
                            .frame(maxWidth: .infinity)
                        Button("导入分析日志文件") { showFilePicker = true }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        Button("手动输入容量") { showManual = true }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                    }

                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    // 怎么拿到手机分析日志
                    VStack(alignment: .leading, spacing: 6) {
                        Text("怎么拿到手机分析日志文件？")
                            .font(.headline)
                        Text("1. 打开设置 → 隐私与安全性 → 分析与改进，把“共享 iPhone 分析”打开。\n2. 充着电连着 Wi-Fi 过一夜，第二天会生成新的日志。\n3. 回到分析与改进 → 分析数据，找到以 Analytics- 开头、日期最新的一份（不要带 Census 的那份），点右上角分享，存到文件里。\n4. 回到这个 App，点“导入分析日志文件”，选刚才那个文件就行。选文件时所有文件都能点，如果某个文件是灰的、点不了，退出重进一次再试。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)
                }
                .padding()
            }
            .navigationTitle("电池健康检查")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { refresh() }
            .fileImporter(
                isPresented: $showFilePicker,
                // 关键修复：之前用 [.data, .json, .plainText]，.ips.ca.synced
                // 这种没有标准类型的文件在 iOS 27 的文件选择器里会被置灰、点不了。
                // .item 是所有文件的基类，用它才能让所有文件都可选，
                // 包括 .ips、.synced、.ips.ca.synced 和没有扩展名的日志文件。
                // 选错了文件（比如带 Census 的那份）也不会闪退，
                // 解析那一步会给出中文提示。
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    importAnalyticsFile(url: url)
                case .failure(let error):
                    message = "选文件失败：\(error.localizedDescription)"
                }
            }
            .sheet(isPresented: $showManual) {
                manualView
            }
        }
    }

    // MARK: - iPhone 14 Pro 的图（手绘，不用图片文件）

    /// 14 Pro 最好认的特征就是灵动岛：屏幕顶上中间那个黑色药丸。
    /// 这里用系统形状画一个：深色钛金属边框 + 屏幕 + 灵动岛 + 侧边按键，
    /// 再配一个 SF Symbols 的 iphone 小图标做点缀。
    private func iPhone14ProImage() -> some View {
        ZStack(alignment: .top) {
            // 机身：圆角矩形，深色钛金属边框
            RoundedRectangle(cornerRadius: 28)
                .stroke(Color.primary.opacity(0.55), lineWidth: 3)
                .background(
                    RoundedRectangle(cornerRadius: 28)
                        .fill(Color(.systemGray6))
                )
                .frame(width: 128, height: 256)
            // 屏幕：比机身小一圈的圆角矩形
            RoundedRectangle(cornerRadius: 22)
                .fill(
                    LinearGradient(
                        colors: [Color.blue.opacity(0.45), Color.purple.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 114, height: 242)
                .padding(.top, 7)
            // 灵动岛：屏幕顶上中间的黑色药丸
            Capsule()
                .fill(Color.black)
                .frame(width: 38, height: 12)
                .padding(.top, 20)
            // 屏幕中间：iphone 图标 + 锁屏时间样子
            VStack(spacing: 6) {
                Image(systemName: "iphone")
                    .font(.system(size: 34))
                    .foregroundColor(.white)
                Text("14 Pro")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
            }
            .padding(.top, 92)
            // 左侧边按键：静音键 + 音量键
            VStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 3, height: 16)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 3, height: 26)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 3, height: 26)
            }
            .offset(x: -66, y: 56)
            // 右侧边按键：电源键
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.primary.opacity(0.55))
                .frame(width: 3, height: 34)
                .offset(x: 66, y: 72)
        }
        .frame(width: 136, height: 264)
    }

    // MARK: - 手动输入

    private var manualView: some View {
        NavigationView {
            Form {
                Section(header: Text("填两个数就能算")) {
                    TextField("设计容量（mAh），iPhone 14 Pro 默认 3200", text: $manualDesign)
                        .keyboardType(.numberPad)
                    TextField("实际最大容量（mAh）", text: $manualEffective)
                        .keyboardType(.numberPad)
                    Text("健康度 = 实际最大容量 ÷ 设计容量 × 100%，精确到小数点后两位。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Section {
                    Button("算出来") {
                        let design = Int(manualDesign)
                        let effective = Int(manualEffective)
                        guard let d = design, d > 0, let e = effective, e > 0 else {
                            message = "请把两个容量都填成数字，设计容量不能是 0。"
                            showManual = false
                            return
                        }
                        battery = BatteryData(
                            designCapacity: d,
                            effectiveMaxCapacity: e,
                            cycleCount: battery?.cycleCount,
                            manufactureDate: battery?.manufactureDate,
                            firstUseDate: battery?.firstUseDate,
                            source: "手动输入"
                        )
                        message = "已用你填的数算出健康度：\(battery?.healthText ?? "")"
                        showManual = false
                    }
                    Button("取消", role: .cancel) { showManual = false }
                }
            }
            .navigationTitle("手动输入")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 读取

    private func refresh() {
        // 只用公开 API 读当前电量和充电状态，不碰任何私有 key。
        let (level, state) = BatteryReader.currentLevel()
        batteryLevel = level
        batteryState = state

        // 自动读取在 iOS 27 上已不可用：readViaUIDevice() 直接返回 nil，
        // 不会闪退。不要在这里编假数。
        if let data = BatteryReader.readViaUIDevice() {
            // 这条分支现在走不到，留着只是为了以后万一恢复了自动读取。
            var fixed = data
            if fixed.designCapacity == nil {
                fixed.designCapacity = defaultDesignCapacityFor14Pro
            }
            battery = fixed
            if let h = fixed.healthPercent {
                message = "自动读取成功，健康度是 \(String(format: "%.2f%%", h))，数据来源：自动读取。"
            } else {
                message = "自动读取到了部分数据，但还缺一个容量，算不出精确健康度。请导入分析日志文件。"
            }
        } else {
            message = "自动读取在 iOS 27 上不可用，请导入分析日志文件或手动输入。"
        }
    }

    private func importAnalyticsFile(url: URL) {
        // 文件名里带 Census 的那份没有电池数据，提前告诉用户，避免白算一场。
        if url.lastPathComponent.contains("Census") {
            message = "你选的是带 Census 的那份，里面没有电池数据。请选以 Analytics- 开头、后面没有 Census 的那份，日期最新的那份。"
            return
        }
        // 沙盒外面的文件要先申请访问权限
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        // 先读一次；如果文件还在 iCloud 上没下载完、直接读会失败，
        // 再用 NSFileCoordinator 协调读一次。
        var data: Data? = try? Data(contentsOf: url)
        if data == nil {
            var coordinatedData: Data?
            var coordinatedError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatedError) { coordinatedURL in
                coordinatedData = try? Data(contentsOf: coordinatedURL)
            }
            data = coordinatedData
        }
        guard let fileData = data else {
            message = "读不到这个文件。可能它还在 iCloud 上没下载完，或者文件被移走了。请先在文件 App 里点一下这个文件，等它下载完（图标上没有云朵了），再回到这里重新选一次。"
            return
        }
        if fileData.isEmpty {
            message = "这个文件是空的（0 字节），里面没有数据。请重新从“分析数据”里分享一份新的 Analytics- 日志文件。"
            return
        }
        guard let parsed = AnalyticsParser.parse(data: fileData) else {
            message = "这个文件里没有找到电池数据。请确认你选的是以 Analytics- 开头、日期最新的一份，不是带 Census 的那份；如果刚开分析数据不满一夜，日志里可能还没有电池数据，明早再试一次。"
            return
        }
        var fixed = parsed
        if fixed.designCapacity == nil {
            fixed.designCapacity = defaultDesignCapacityFor14Pro
        }
        battery = fixed
        if let h = fixed.healthPercent {
            message = "已从分析日志算出健康度：\(String(format: "%.2f%%", h))，循环次数：\(fixed.cycleCount.map { "\($0)" } ?? "未知")。"
        } else {
            message = "日志里找到了循环次数，但还缺容量数据，算不出健康度。请试试日期更新的一份日志。"
        }
        // 顺便刷新一下当前电量
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryLevel = UIDevice.current.batteryLevel
        batteryState = UIDevice.current.batteryState
    }

    // MARK: - 小组件

    private func infoCard(title: String, value: String, unit: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundColor(.secondary)
            Text(value)
                .font(.title2)
                .bold()
            Text(unit)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func row(title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func mAhText(_ v: Int?) -> String {
        v.map { "\($0)" } ?? "—"
    }

    private var batteryLevelText: String {
        batteryLevel < 0 ? "—" : "\(Int(batteryLevel * 100))"
    }

    private var chargingText: String {
        switch batteryState {
        case .charging: return "充电中"
        case .full: return "已充满"
        case .unplugged: return "未充电"
        default: return "%"
        }
    }

    private func healthColor(for data: BatteryData?) -> Color {
        guard let h = data?.healthPercent else { return .primary }
        if h >= 90 { return .green }
        if h >= 80 { return .orange }
        return .red
    }
}
