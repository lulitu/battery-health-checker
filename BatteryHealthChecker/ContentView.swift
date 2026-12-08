import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var battery: BatteryData? = nil
    @State private var message: String = "自动读取在 iOS 27 上不可用，请导入分析日志文件或手动输入，那两条路最稳。"
    @State private var showFilePicker = false
    @State private var showManual = false
    // LiveContainer 专用：App 自己能看到的文件夹里找到的日志
    @State private var showLCFiles = false
    @State private var lcFiles: [URL] = []
    @State private var lcScanMessage: String = ""
    // 正在后台读/解析大文件时，显示“正在读取…”而不是卡住没反应。
    // 31 MB 的日志在主线程读加解析要卡几十秒，用户会以为点了没反应。
    @State private var isImporting = false
    @State private var lcImportMessage: String = ""
    @State private var importingFileName: String = ""
    // 粘贴日志内容（文件实在选不到时的备用路）
    @State private var showPaste = false
    @State private var pasteText: String = ""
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
                        Text("上面这个“导入分析日志文件”是系统文件选择器，只有用 SideStore 直接装成独立 App 时才能用。装在 LiveContainer 里时选不到外面的文件，请用下面 LiveContainer 专用的办法。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("手动输入容量") { showManual = true }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                    }

                    // ===== LiveContainer 专用导入 =====
                    VStack(alignment: .leading, spacing: 10) {
                        Text("装在 LiveContainer 里？用这里导入")
                            .font(.headline)
                        Text("在 LiveContainer 里打开时，App 只能看到自己的文件夹，看不到文件 App 里别的文件。所以要先把日志文件放进 App 能看到的地方，再点下面的按钮。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Button("从 LiveContainer 导入日志") {
                            scanForAnalyticsFiles()
                            showLCFiles = true
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                        Button("粘贴日志内容") { showPaste = true }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        Text("“粘贴日志内容”是最后的备用办法：文件怎么都选不到时，在文件 App 里打开日志文件，复制里面带 MaximumFCC、NominalChargeCapacity、CycleCount 那些字的几行，粘贴到这里也能算。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    // 怎么拿到手机分析日志
                    VStack(alignment: .leading, spacing: 6) {
                        Text("怎么拿到手机分析日志文件？")
                            .font(.headline)
                        Text("1. 打开设置 → 隐私与安全性 → 分析与改进，把“共享 iPhone 分析”打开。\n2. 充着电连着 Wi-Fi 过一夜，第二天会生成新的日志。\n3. 回到分析与改进 → 分析数据，找到以 Analytics- 开头、日期最新的一份（不要带 Census 的那份），点右上角分享，存到文件里。\n4. 如果是独立安装的 App：回到这个 App，点“导入分析日志文件”，选刚才那个文件就行。选文件时所有文件都能点，如果某个文件是灰的、点不了，退出重进一次再试。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Text("在 LiveContainer 里怎么放文件？")
                            .font(.headline)
                            .padding(.top, 6)
                        Text("1. 先在文件 App 里找到刚存好的 Analytics- 日志文件，长按它，点“拷贝”。\n2. 在文件 App 里打开“我的 iPhone → LiveContainer”文件夹，点进去，找到这个 App 自己的文件夹（名字和 App 有关，里面有个 Documents 文件夹），把文件粘贴进去。如果找不到 App 自己的文件夹，就粘贴到 LiveContainer 的 Documents 文件夹里。\n3. 回到这个 App，点“从 LiveContainer 导入日志”，能看到刚才放进去的文件，点一下就能算。文件有 30 MB 左右，点下去后要读几秒，页面上会显示“正在读取…”，别急着退出。\n4. 如果还是看不到文件：检查文件是不是还在 iCloud 上没下载完（图标上有小云朵就先点一下，等云朵没了再试）；或者用“粘贴日志内容”那个办法。")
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
            .sheet(isPresented: $showLCFiles) {
                lcFilesView
            }
            .sheet(isPresented: $showPaste) {
                pasteView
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

    // MARK: - LiveContainer 专用：列出 App 自己能看到的日志文件

    private var lcFilesView: some View {
        NavigationView {
            List {
                if !lcScanMessage.isEmpty {
                    Text(lcScanMessage)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                // 正在读大文件时：留在本页显示进度，不要先关掉，
                // 否则点了半天主页也没动静，像点了没反应。
                if isImporting {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView()
                        Text("正在读取 \(importingFileName)，请稍等…")
                            .font(.footnote)
                        Text("这份文件有 30 MB 左右，读完要几秒，别急着退出。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                if !lcImportMessage.isEmpty {
                    Text(lcImportMessage)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                if lcFiles.isEmpty && !isImporting {
                    Text("这里没有找到 Analytics- 日志文件。\n\n请先按下面“在 LiveContainer 里怎么放文件？”的办法，把日志文件拷贝到 LiveContainer 的文件夹里，再点一次“从 LiveContainer 导入日志”。也可以关掉这里，改用“粘贴日志内容”。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                ForEach(lcFiles, id: \.path) { url in
                    Button {
                        // 注意：这里不要先关掉本页。读文件和解析都在后台做，
                        // 算完了才关；算不出来也留在这里显示原因。
                        importAnalyticsFile(url: url, fromLC: true)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                            Text(fileSizeText(url))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .disabled(isImporting)
                }
                Button("重新找一遍") { scanForAnalyticsFiles() }
                    .font(.footnote)
                    .disabled(isImporting)
            }
            .navigationTitle("LiveContainer 里的日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showLCFiles = false }
                }
            }
        }
    }

    // MARK: - 粘贴日志内容（文件实在选不到时的备用路）

    private var pasteView: some View {
        NavigationView {
            Form {
                Section(header: Text("把日志里跟电池有关的那几行粘贴进来")) {
                    Text("在文件 App 里打开 Analytics- 日志文件，找到带 MaximumFCC、NominalChargeCapacity、CycleCount 这些字的行，复制几行粘贴到下面。不用全粘，粘几行有用的就行。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    TextEditor(text: $pasteText)
                        .frame(minHeight: 200)
                        .font(.system(.body, design: .monospaced))
                }
                Section {
                    Button("算出来") {
                        let text = pasteText
                        showPaste = false
                        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            message = "粘贴框是空的，先把日志里那几行复制过来再点“算出来”。"
                            return
                        }
                        let (parsedOpt, diagnostic) = AnalyticsParser.parseWithDiagnostic(text: text)
                        guard var parsed = parsedOpt else {
                            message = "粘贴的内容里没有找到电池数据。\(diagnostic.reason)请确认粘的是带 MaximumFCC、NominalChargeCapacity 或 CycleCount 的行；如果只粘了一两行不全，多粘几行再试一次。"
                            return
                        }
                        if parsed.designCapacity == nil {
                            parsed.designCapacity = defaultDesignCapacityFor14Pro
                        }
                        battery = parsed
                        if let h = parsed.healthPercent {
                            message = "已从粘贴的内容算出健康度：\(String(format: "%.2f%%", h))，循环次数：\(parsed.cycleCount.map { "\($0)" } ?? "未知")。"
                        } else {
                            message = "粘贴的内容里找到了循环次数，但还缺容量数据，算不出健康度。请多粘几行带 MaximumFCC 或 NominalChargeCapacity 的内容。"
                        }
                    }
                    Button("取消", role: .cancel) { showPaste = false }
                }
            }
            .navigationTitle("粘贴日志内容")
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

    // MARK: - LiveContainer 专用：找 App 自己能看到的日志文件
    //
    // 为什么要多这一路：装在 LiveContainer 里时，App 是访客 App，
    // 系统文件选择器（.fileImporter）打不开外面的文件 App，
    // 所以“导入分析日志文件”那个按钮在 LiveContainer 里点不了文件。
    // 但 App 自己的 Documents 文件夹它是一定能读到的，
    // 只要用户先在文件 App 里把日志文件拷贝到 LiveContainer 的文件夹里，
    // 这里就能直接列出来、点一下解析，不用经过系统文件选择器。
    // 免费 Apple ID 只能装 3 个侧载 App、10 个 App ID，
    // LiveContainer 里装访客 App 不占这个名额，所以用户不想用
    // SideStore 直接装，这一路就是为他留的。

    /// LiveContainer 里一个访客 App 能读到的文件夹。
    /// 按顺序试：自己的 Documents、Library、以及 Documents 旁边的
    /// LiveContainer 共享文件夹（如果系统放行的话）。
    private func lcCandidateDirectories() -> [URL] {
        var dirs: [URL] = []
        let fm = FileManager.default
        if let doc = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(doc)
            // Documents 的父目录下有时能看到 LiveContainer 的共享区
            dirs.append(doc.deletingLastPathComponent())
        }
        if let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask).first {
            dirs.append(lib)
        }
        // LiveContainer 常用的共享文件夹名，存在就顺便找找
        if let doc = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            for name in ["LiveContainer", "Shared", "Inbox"] {
                dirs.append(doc.appendingPathComponent(name))
            }
        }
        return dirs
    }

    /// 在上面那些文件夹里（最多往下翻 3 层）找 Analytics- 开头的日志文件。
    /// 带 Census 的那份没有电池数据，排在后面；不带 Census 的排在前面。
    private func scanForAnalyticsFiles() {
        var found: [URL] = []
        var seen = Set<String>()
        var checked: [String] = []
        let fm = FileManager.default
        for dir in lcCandidateDirectories() {
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            var depth = 0
            for case let url as URL in enumerator {
                // 控制一下翻的深度，别把整个沙盒翻个遍
                let relative = url.path.replacingOccurrences(of: dir.path, with: "")
                depth = relative.components(separatedBy: "/").count
                if depth > 4 { continue }
                let name = url.lastPathComponent
                guard name.hasPrefix("Analytics-"),
                      name.contains(".ips"),
                      !seen.contains(url.path) else { continue }
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
                seen.insert(url.path)
                found.append(url)
            }
            checked.append(dir.lastPathComponent)
        }
        // 不带 Census 的在前，带 Census 的在后；同组里按文件名倒序（日期新的在前）
        found.sort {
            let aCensus = $0.lastPathComponent.contains("Census")
            let bCensus = $1.lastPathComponent.contains("Census")
            if aCensus != bCensus { return !aCensus }
            return $0.lastPathComponent > $1.lastPathComponent
        }
        lcFiles = found
        lcImportMessage = ""
        if found.isEmpty {
            lcScanMessage = "找了一圈，没找到 Analytics- 日志文件。查过的文件夹：\(checked.joined(separator: "、"))。请先把日志文件拷贝到 LiveContainer 的文件夹里再试一次。"
        } else {
            let first = found[0]
            lcScanMessage = "找到了 \(found.count) 份，日期新的在前面，点一份就能算（\(first.lastPathComponent)，\(fileSizeText(first))）。点下去后要读几秒，页面上会显示“正在读取…”，别急着退出。带 Census 的那份没有电池数据，尽量别选它。"
        }
    }

    /// 文件大小写成人能看懂的样子，比如 31.3 MB。
    private func fileSizeText(_ url: URL) -> String {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber {
            let bytes = size.int64Value
            if bytes >= 1_000_000 { return String(format: "%.1f MB", Double(bytes) / 1_000_000.0) }
            if bytes >= 1_000 { return String(format: "%.0f KB", Double(bytes) / 1_000.0) }
            return "\(bytes) 字节"
        }
        return ""
    }

    private func importAnalyticsFile(url: URL, fromLC: Bool = false) {
        // 文件名里带 Census 的那份没有电池数据，提前告诉用户，避免白算一场。
        if url.lastPathComponent.contains("Census") {
            let msg = "你选的是带 Census 的那份，里面没有电池数据。请选以 Analytics- 开头、后面没有 Census 的那份，日期最新的那份。"
            message = msg
            if fromLC { lcImportMessage = msg }
            return
        }
        // 先马上给反馈：不要等读完才有动静，否则像点了没反应。
        // 31 MB 的文件在主线程读加解析要卡几十秒，所以读和解析都放后台线程做，
        // 主线程只负责显示“正在读取…”，算完了再回主线程更新主页。
        let sizeText = fileSizeText(url)
        isImporting = true
        importingFileName = url.lastPathComponent
        let waitText = "正在读取 \(url.lastPathComponent)（\(sizeText)），请稍等几秒…"
        message = waitText
        if fromLC { lcImportMessage = waitText }
        // 沙盒外面的文件要先申请访问权限，读完再还回去。
        let ok = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async {
            // 先读一次；如果文件还在 iCloud 上没下载完、直接读会失败，
            // 再用 NSFileCoordinator 协调读一次。
            let readData: Data? = {
                if let direct = try? Data(contentsOf: url) { return direct }
                var coordinatedData: Data?
                var coordinatedError: NSError?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatedError) { coordinatedURL in
                    coordinatedData = try? Data(contentsOf: coordinatedURL)
                }
                return coordinatedData
            }()
            if ok { url.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                self.isImporting = false
                self.importingFileName = ""
                guard let fileData = readData else {
                    let msg = "读不到这个文件。可能它还在 iCloud 上没下载完，或者文件被移走了。请先在文件 App 里点一下这个文件，等它下载完（图标上没有云朵了），再回到这里重新选一次。"
                    self.message = msg
                    if fromLC { self.lcImportMessage = msg }
                    return
                }
                if fileData.isEmpty {
                    let msg = "这个文件是空的（0 字节），里面没有数据。请重新从“分析数据”里分享一份新的 Analytics- 日志文件。"
                    self.message = msg
                    if fromLC { self.lcImportMessage = msg }
                    return
                }
                let (parsed, diagnostic) = AnalyticsParser.parseWithDiagnostic(data: fileData)
                guard var fixed = parsed else {
                    let msg = "读完了（\(sizeText)），但\(diagnostic.reason)请确认你选的是以 Analytics- 开头、日期最新的一份，不是带 Census 的那份；如果刚开分析数据不满一夜，日志里可能还没有电池数据，明早再试一次。"
                    self.message = msg
                    if fromLC { self.lcImportMessage = msg }
                    return
                }
                if fixed.designCapacity == nil {
                    fixed.designCapacity = defaultDesignCapacityFor14Pro
                }
                self.battery = fixed
                if let h = fixed.healthPercent {
                    let msg = "已从分析日志算出健康度：\(String(format: "%.2f%%", h))，循环次数：\(fixed.cycleCount.map { "\($0)" } ?? "未知")。"
                    self.message = msg
                    if fromLC {
                        self.lcImportMessage = msg
                        // 算出来了才关掉本页，回到主页看大数字。
                        self.showLCFiles = false
                    }
                } else {
                    let msg = "日志里找到了循环次数，但还缺容量数据，算不出健康度。请试试日期更新的一份日志。"
                    self.message = msg
                    if fromLC { self.lcImportMessage = msg }
                }
                // 顺便刷新一下当前电量
                UIDevice.current.isBatteryMonitoringEnabled = true
                self.batteryLevel = UIDevice.current.batteryLevel
                self.batteryState = UIDevice.current.batteryState
            }
        }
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
