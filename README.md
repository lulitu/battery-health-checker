# 电池健康检查

一个给 iPhone 用的原生 App（SwiftUI），用来看电池健康度，精确到小数点后两位。

系统设置里只显示整数，比如 96%。这个 App 会算出 96.37% 这种精确数。

## 主界面长什么样

打开 App，最上面就是 iPhone 14 Pro：

```
┌──────────────────────────────┐
│   ┌──────────────┐           │
│   │  ┌────────┐  │  ← 灵动岛  │
│   │  │ ●●●●●● │  │  （那个药丸）│
│   │  │  📱     │  │           │
│   │  │  14 Pro │  │           │
│   │  └────────┘  │           │
│   └──────────────┘           │
│       iPhone 14 Pro          │
│         96.37%               │
│  系统只显示整数，这里精确到   │
│  小数点后两位                │
└──────────────────────────────┘
```

最上面那张卡里，手绘了一个 14 Pro 的样子：深色钛金属边框、
屏幕顶上中间那个黑色药丸就是灵动岛，屏幕中间还有 iphone 图标
和“14 Pro”几个字，一眼就能认出来是 14 Pro，不用图片文件，
是直接用代码画的。

再往下是四张小卡片（设计容量 / 实际最大容量 / 循环次数 /
当前电量），然后是数据来源、制造日期、首次使用，最后是三个按钮
（重新读取 / 导入分析日志文件 / 手动输入容量）。

健康度颜色：90% 以上是绿色，80%–90% 是橙色，80% 以下红色；
没数据时显示 `--.--%`，不会编一个假数。

## 精确到小数点后两位是怎么算的

健康度 = 实际最大容量 ÷ 设计容量 × 100%

比如 iPhone 14 Pro 设计容量是 3200 mAh，如果实际最大容量是 3084 mAh，
那就是 3084 ÷ 3200 × 100% = 96.37%。

## 三种拿数据的办法（按顺序试）

### 1. 自动读取（不一定能成功，要先说清楚）

App 会试着从 UIDevice 内部把 IOKit 那份电池字典取出来，
就是 eldoogy/PowerData 那个思路：不直接调私有 IOKit 接口，
而是用 KVC 从 UIDevice 对象上取字典，再找里面的
DesignCapacity、NominalChargeCapacity / AppleRawMaxCapacity、CycleCount。

**但是在 iOS 26 / 27 上，苹果把这条路收得很紧，很可能取不到。**
App 里写了这个尝试，取不到会老实告诉你“自动读取失败”，
不会给你编一个假数。这不是 App 的 bug，是 iOS 不让。

### 2. 导入分析日志文件（最稳，推荐）

1. 打开设置 → 隐私与安全性 → 分析与改进，把“共享 iPhone 分析”打开。
2. 充着电连着 Wi-Fi 过一夜，第二天会生成新的日志。
3. 回到分析与改进 → 分析数据，找到以 `Analytics-` 开头、日期最新的一份
   （不要带 Census 的那份），点右上角分享，存到文件里。
4. 回到这个 App，点“导入分析日志文件”，选刚才那个文件。
   App 会从里面找 MaximumFCC / NominalChargeCapacity / CycleCount / DesignCapacity，
   算出精确到小数点后两位的健康度。

### 3. 手动输入

如果你已经从电脑工具（比如 iMazing、爱思）那里知道了两个毫安数，
直接在 App 里填进去就能算。

## 怎么编译出 IPA

### 办法一：GitHub Actions 自动编（推荐，不用电脑）

1. 把这个仓库推到 GitHub。
2. 点 Actions → Build unsigned IPA → Run workflow（push 到 main 分支也会自动跑）。
3. 跑完后在 Artifacts 里下载 `BatteryHealthChecker-unsigned-ipa`，
   里面就是未签名的 `BatteryHealthChecker-unsigned.ipa`。

工作流用的是 `xcodebuild` + `CODE_SIGNING_ALLOWED=NO`，
编出来的包是未签名的，SideStore 可以用你自己的免费 Apple ID 重签。

### 办法二：在 Mac 上自己编

```bash
xcodebuild -project BatteryHealthChecker.xcodeproj \
  -scheme BatteryHealthChecker -configuration Release -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO
```

然后把 `build/Build/Products/Release-iphoneos/BatteryHealthChecker.app`
放进 `Payload/` 文件夹，打包成 zip，改后缀为 `.ipa`。

## 怎么装到手机上（SideStore）

1. 把未签名的 IPA 传到手机上的“文件”App 里。
2. 打开 SideStore → 我的 App → 右上角 + → 选这个 IPA。
3. SideStore 会用你自己的免费 Apple ID 给它签名、装上。
4. 装好后点开就是真 App，不用每次打开浏览器。

注意：免费账号签的 App 只有 7 天有效期，SideStore 会自动帮你续，
跟 LiveContainer 一个道理。

## 工程说明

- 语言：Swift 5，界面：SwiftUI
- 目标系统：iOS 16.0+（iPhone 14 Pro 的 iOS 27.3 能用）
- 没有第三方依赖，没有越狱要求，没有私有权限
- Bundle ID：`com.lulitu.BatteryHealthChecker`
- 文件：
  - `BatteryHealthChecker/App.swift`：入口
  - `BatteryHealthChecker/ContentView.swift`：主界面（中文），最上面是手绘的 iPhone 14 Pro（灵动岛）+ 机型名 + 大号健康度
  - `BatteryHealthChecker/BatteryData.swift`：电池数据 + 自动读取
  - `BatteryHealthChecker/AnalyticsParser.swift`：解析分析日志
  - `.github/workflows/build-ipa.yml`：自动编译出未签名 IPA
