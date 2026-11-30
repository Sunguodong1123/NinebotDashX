# NinebotDashX 2.6.12 · 九款仪表盘

2.6.12 在首页「电池遥测 → 蓝牙续航来源」选择常规（0x25）或精准（0xAF），设置会记忆。车辆连接后读取所选寄存器，按 0.1 km 显示。未收到有效回包时显示「—」。构建 30 可在配对页选中手机当前已连接的兼容 BLE 设备。已保存的车辆可直接选用，首次配对会核对同一设备的车辆广播。构建 29 为实时车速增加停车归零和起步阈值，停车等待时继续计算已连接行程的时长。构建 26 已移除手动续航采样。构建 28 从九号仪表返回本次投屏的首个有效心跳开始统计行程，断线待机期间暂停，自动重投确认后续计。新手动投屏连接成功后开始新行程。构建 27 将九款主题的当前时间统一到 5 寸仪表顶部，与原厂状态图标同排。

2.6.11 在「电池遥测 → 原厂电池 · V2 → 续航采样」加入常规／精准模式对照。两次采样都读取当前车辆同一个 0x25 字段，由用户标记原厂所选模式。可填写原厂公里数并复制对照结果。

2.6.10 修正车辆重新上电后的自动重投。原车蓝牙快速重连并认证，或原连接上仪表电量应答先中断再恢复，均可触发重投。蓝牙待机只读取原厂电量来判断仪表是否重新上线。仪表 Wi-Fi 晚于蓝牙恢复时继续等待。手机已锁屏时，重投首帧直接使用 NV12 输入。待机首页可立即重试，也可单独取消本次自动重投。

2.6.9 调整「宝马运动」和「运动霓虹」功率圆表。输出增加时，亮弧末端的橙红光晕沿刻度移动，逐渐扩散至红色。收电时红光随实时功率减弱，进入回收后显示绿色。

2.6.8 根据录屏校正九套主题的功率显示。输出与回收分别按各自的峰值调整量程，宝马运动的功率环按负载分为 ECO、SPORT、BOOST 和 MAX，减速回收时以绿色显示负功率。模拟骑行包含相同的输出和回收变化。

2.6.7 加入「设置 → 仪表盘 → 极速动态」，默认开启。超过当前满刻度的 75% 时，各主题的速度刻度或车速数字开始扫光。刷新本次极速时，极速读数下方会短暂亮起。模拟骑行和实车使用相同的绘制逻辑。

2.6.6 按 NinebotDash 1.3.8 的五寸画面重新绘制九套主题，新增锋线竞速和动能竞速。流萤主题使用 1.3.8 IPA 内的角色、机甲与标识图层。

2.6.5 移除 Power Max，原先使用该主题的用户升级后切换到超跑座舱。

2.6.4 新增「超跑座舱」，支持主题壁纸和功率／纵向 G 自动切换。

2.6.3 为九号 5 寸新增 H.264 编码恢复。提交失败、压缩失败，或有新画面等待但连续 2 秒未收到回调时，保留 UDP 心跳并按 1、2、4 秒间隔尝试重建编码器。已出画后退入后台遇到编码故障时改用 CPU 转换的 NV12 输入。后台连续失败后，每 15 秒重试一次；解锁回到前台会立即重试待恢复的编码器。新会话从关键帧恢复。前台连续失败会显示最后的错误。编码使用 64 位单调时间戳。

上车核对时先确认仪表正常出画，再锁屏。设置里的诊断日志会记录进入后台、编码故障的阶段和原因，以及恢复后的第一个完整关键帧。手机被系统挂起时，恢复动作要等 App 获得运行时间才能执行。

2.6.2 对齐了 CarWithin 九号 5 寸视频源端口。手机与仪表分别使用 UDP 5012 传视频、5013 传心跳。启动时端口被占用会显示具体端口，并在 1、3、6 秒后重试。若仅手机视频端口 5012 持续占用，兼容模式会临时使用系统分配的视频源端口，收到 5013 仪表心跳后才发送视频。5013 持续被占用时会结束本次尝试并提示释放端口。首次心跳一直没有回应时，最多重新打开两次网络连接。首次收到心跳后重新请求关键帧；关键帧完整发送后才继续发依赖帧。设置中的帧率决定投屏定时器的目标频率。

2.6.1 在七款主题中加入 iPhone 本地时钟，沿用系统的时区和短时间格式，默认开启。可在「设置 → 仪表盘 → 显示当前时间」关闭。手机预览和投屏共用相同的时间文字，原来的骑行时长继续单独显示。

2.6.0 新增「设置 → 推流 → 重新上电后自动重投」，默认开启。首次手动启动后，如果已配对车辆蓝牙重连，或仪表的心跳中断又恢复，App 会尝试恢复当前主题。手动停止或在待机时关闭此选项，将取消本次重投。手机需连回仪表 Wi-Fi，App 需能继续运行。未配对时仅能在仪表重新开放投屏通道后恢复视频。该功能根据连接变化判断仪表是否上线，尚待 MMAX2 110P 实车验证。

2.5.2 修复了五寸仪表 UDP 接收持续占用推流队列的问题。诊断日志分别记录仪表心跳回应和首帧 H.264 已发送，方便与实车出画时间核对。

各主题按各自布局读取遥测。「宝马运动」在上方显示电量、电压及续航，右侧显示输出或回收功率。

启动仪表投屏后，可在首页「电池遥测 → 原厂电池 · V2」逐项对照真实读数。三个字段根据 [OpenNinebot 的只读遥测定义](https://github.com/shj56166/OpenNinebot/blob/main/modules/ninebot-java/src/main/java/org/openninebot/reference/app/NinebotTelemetryCodec.java) 独立实现。MMAX2 110P 具体固件需实车核对。功率单位为 W。

首页选好主题后点「更换壁纸」，可选择静态照片、GIF、视频或实况照片。GIF 按原帧时长循环，视频和实况照片的动态片段静音循环。壁纸居中裁切以填满 848 × 480，手机预览与投屏使用同一帧。九款主题各自保存选择，升级后原有静态壁纸继续生效。「恢复默认」只重置当前主题。


这个版本基于 midi89888i/NinebotDashX 的 e252ee9，在首页的「仪表 UI 主题」中可以选择九款原生动态表盘，首页或设置中的「速度表最高刻度」提供 25、40、60、80、100、120 km/h 六个预设，也可输入 1 至 300 的整数。App 会记住上次选择，修改量程只影响显示，行程极速按本次测速计算。手机预览与车机视频帧共用同一份数据和绘制代码。模拟骑行可在离车时试用，设置中可选仅 GPS 或蓝牙＋GPS 混合测速，V2 投屏确认后读取原车电量、剩余续航和带正负号的瓦数。缺失或过期的电量和功率按字段回退到已启用的 ANT BMS，小哈广播可补充电量。无来源时显示破折号。

主题参考了 zyfzsi/NinebotDash 的公开展示，本版本独立绘制，各项动效与原版有差异。流萤角色使用原版图层。软件许可和上游致谢见 COPYING 与文末。本地 Release 版本为 2.6.12（30）。

在 NinebotDash v1.3.1 基础上重构的九号 5 寸仪表投屏 App，本版本解决两个核心需求：

## 本版本与原版差异

### 1. 新增蚂蚁 ANT BMS 实时电池数据（原只有小哈）

- 设置 → 电池与 BMS，开启「读取并显示 ANT BMS」，扫描并**明确选择**自己的 ANT 设备（不按信号自动猜）。
- 通过 `FFE0` 服务 / `FFE1` 收发特征订阅实时帧，每秒发送只读查询 `7E A1 01 00 00 F5 58 62 AA 55`。
- 显示：电量、总压、电流（带充放电符号）、实时功率、最高温度、MOS 温度、单体压差、容量/剩余容量、告警状态。
- 仪表主画面直接吃 ANT 数据：功率条、电压、温度、压差全部进 6 项遥测；电量来源优先级 **原车 V2 > ANT BMS > 小哈广播 > 无（显示 —）**。
- 严格只读：绝不写入电池配置，不发送充放电/均衡/保护控制命令；超过 5 秒无有效数据自动判定失联重连。
- 协议移植自 [carwithin](https://github.com/ZaNgVVB/carwithin)（帧结构/CRC 校验自 maibms，MIT）。

### 2. 移植 carwithin 的车辆连接逻辑（不再依赖九号出行开投屏）

- **首次配对（仅需一次）**：车辆通电，打开「车辆配对」→ 扫描附近车辆 → 选中 → 建立本机配对 → **等 5–8 秒提示「车机已就绪」后再短按车上 P 键**确认。
- 之后每次使用：直接点「启动仪表投屏」，App 自动通过 BLE 完成 V2 认证（AES-CCM 会话密钥存在本机钥匙串），向仪表发送 `0x71` 导航开启指令，仪表自动进入投屏导航模式——**全程不需要打开九号出行 App**。
- 停止投屏时自动发送 `0x71` 停止导航并断开车辆连接；仪表主动退出导航时不会反复重开。
- 若九号出行连过蓝牙导致认证失败：一键重新配对（按 P 键）即可恢复，无需删除重扫。
- 未配对车辆时退回原版行为：假定已通过九号出行手动开启投屏，直接 UDP 推流。

### 3. 保留/重建的原版能力

- UDP 5012/5013 H.264 投屏管线（与原版/carwithin 同协议）：心跳、RTT 统计、仪表丢包报告、BYE 停止信号、关键帧 SPS/PPS 注入。
- 848×480 原生渲染，GPS + 50Hz IMU 惯导融合测速，7 套重绘主题（流萤·萨姆 / 超维引擎 / 宝马运动 / 运动霓虹 / 赛道遥测 / 极简高亮 / 超跑座舱）。
- 小哈锂电 `HBB...SOC0XX` 广播扫描保留，与 ANT BMS 并存（ANT 优先）。
- 后台模式：location + bluetooth-central + audio，锁屏放兜里持续推流。

## 已知差异（与原版 v1.3.1 对比）

| 功能 | 状态 |
|---|---|
| V3 离线凭证实车车速/电机功率 | **未移植**：原版逆向后实现较复杂，本版支持 V2 车速和手机 GPS 混合显示；ANT BMS 用户的功率/电量/电压反而更精准 |
| 六主题中的流萤 Live2D / 宝马 / 霓虹 | 本版本提供七套重绘主题，部分动效与原版有差异 |
| HTTP 预览服务器 | 未移植 |
| 电压模拟电量/铅酸曲线 | 未移植（ANT BMS 电压为真实值） |

## 验证原车遥测

在项目根目录运行以下命令，可用合成回包检查读数、会话限制、独立超时和数据回退。

```sh
swiftc NinebotDashX/{StockVehicleTelemetry,TelemetryModels,VehicleBLEFrame,VehicleNavigationPolicy,Localization}.swift Tests/StockVehicleTelemetry/main.swift -o /tmp/ninebot-stock-test
/tmp/ninebot-stock-test
```

## 验证断线与恢复

在 macOS 上运行模拟仪表测试，覆盖退出导航、短时丢包、断电后心跳恢复、恢复首帧和手动停止。

```sh
swiftc NinebotDashX/{NinebotStreamer,NinebotProtocol,Localization,ProjectionWakeMonitor,NinebotSocketError}.swift Tests/StreamerScheduling/main.swift -o /tmp/ninebot-stream-test
/tmp/ninebot-stream-test
```

还可以在 Mac 上用真实的本地 UDP 套接字检查 5012/5013 的占用报错、占用解除后的重试，以及停止后两个端口的释放。测试时应保持本机这两个端口空闲。

```sh
swiftc NinebotDashX/{NinebotStreamer,NinebotProtocol,NinebotUDPSocket,NinebotSocketError,Localization}.swift Tests/UDPPorts/main.swift -o /tmp/ninebot-udp-test
/tmp/ninebot-udp-test
```

锁屏视频输入测试（macOS / Xcode）：

```sh
swiftc NinebotDashX/{NinebotH264Encoder,NinebotProtocol,Localization}.swift Tests/LockedVideoInput/main.swift -o /tmp/ninebot-video-test
/tmp/ninebot-video-test
# 可用 VideoToolbox 时，额外编码前台和恢复时的两种输入并检查 SPS、PPS 和 IDR
/tmp/ninebot-video-test --encode
```

## 构建 IPA

本仓库不包含签名证书，构建产物为**未签名 IPA**，用 TrollStore / Sideloadly / AltStore / 爱思助手 签名安装（iOS 16+）。

覆盖安装时请保留旧版，并沿用旧版签名后的完整 Bundle ID 和相同 App ID 前缀。易签用户可沿用上一版的证书和描述文件，签名后核对完整 Bundle ID，再安装新版。

### 方式 A：GitHub Actions（推荐，无需 Mac）

1. Fork 本仓库，进入 Actions 页启用 workflow。
2. 手动触发 **Build unsigned IPA**，等待完成后在 Artifacts 下载对应构建的 IPA。

### 方式 B：本地 Xcode

```sh
xcodebuild -project NinebotDashX.xcodeproj -scheme NinebotDashX \
  -configuration Release -sdk iphoneos -arch arm64 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" build
# 产物在 DerivedData/.../Release-iphoneos/NinebotDashX.app
# mkdir Payload && cp -r 该app Payload/ && zip -r unsigned.ipa Payload
```

## 使用方法

1. **首次**：车辆通电 → App「车辆配对」→ 扫描选中车辆 → 建立本机配对 → 等震动提示「车机已就绪」→ 短按车上 P 键 → 在已配对列表勾选车辆。
2. **ANT BMS**：电池与 BMS → 开启 → 扫描并选中自己的 ANT 设备绑定。
3. **日常**：iPhone 连上仪表 Wi-Fi（首次配对后导航会自动带出）→ 点「启动仪表投屏」→ 完事。锁屏揣兜即可。
4. 若使用未配对模式：先在九号出行手动开启仪表投屏，再回 App 直接启动。

## 排错

- **画面上下颠倒**：注释 `DashboardRenderer.swift` `render()` 中的 `ctx.translateBy`/`ctx.scaleBy` 两行重建。
- **一直「等待九号仪表回应」**：确认 iPhone 已连仪表 Wi-Fi、仪表 IP 正确（默认 192.168.1.1）、无其他投屏 App 占用 UDP 5012/5013。
- **配对认证失败**：九号出行必须从后台彻底划掉；仍失败用「一键重新配对（按 P 键）」。
- **ANT BMS 无数据**：确认是蚂蚁保护板（蓝牙名通常以 ANT 开头），退出其他 BMS App。

## 许可与致谢

- 车辆 BLE 连接/配对/加密与 ANT BMS 读取移植自 [carwithin](https://github.com/ZaNgVVB/carwithin)（AGPL-3.0-only；ANT 帧解析源自 maibms，MIT）。
- 九号 UDP 投屏协议适配自 xmz28/ninebot_pro。
- 本项目按 AGPL-3.0-only 分发；请保留原许可与致谢。
