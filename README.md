# NinebotDashX

把骑行仪表投到九号电动自行车的五寸车机。当前公开版为 iOS **2.9.4（构建 88）** 和 Android **0.4.23**。

[下载最新版 IPA 和 APK](https://github.com/huajiaoshu520/NinebotDashX/releases/latest)

首页会检查 GitHub 新版本。更新卡片显示已安装版本和可下载版本，点「前往下载」打开对应 Release。点 × 只隐藏当前这次发布，设置里仍可手动检查。

iOS 公开版从构建 87 起使用独立标识 `com.huajiaoshu520.ninebotdashx`。首次从旧标识切换时，iPhone 会将它作为新 App 安装，原设置留在旧 App。已安装公开版构建 87 的用户可用原签名覆盖更新。

打开「仪表主题 → 主题商店」即可下载风切线、星轨邮局、钛曜巨盘、月球、光点、掌上街机和投币乐园。从 iOS 构建 88 和 Android 0.4.23 起，App 支持 v2 矢量主题，GitHub Actions 上架兼容主题后即可在商店下载。已下载的主题可离线使用，从右向左滑动可更新或删除。NinebotDashX 为非官方衍生版本，主题来源、作者和改编日期见商店详情。 [主题商店说明](docs/theme-store.md) · [上游许可与声明](LICENSES/NinebotDash-theme-upstream/NOTICE)

支持原厂胎压遥测的车辆会在仪表上显示前后轮胎压和胎温。离车时手机可在预览画面内直接查看 F／R 示例读数，读到实测值时优先显示实测。实车投屏时，支持的仪表会根据画面亮度切换原厂状态栏配色。

支持相关 Gen2 字段的车辆优先显示原车本次里程和运行时长。缺失或过期的项目会显示 DashX 本机统计。本次里程按 MMAX90 实测的 0.1 km 单位解码，其他固件的单位和计时方式以实车对照为准。

## 骑行导航（高德或百度）

双端首页的「启用导航」默认开启。关闭时会结束 DashX 当前导航及地图共享，并收起仪表地图。车速、电量和仪表投屏继续工作。

首页打开骑行导航，在「地图服务」选择高德或百度，允许精确定位。高德沿用现有 Web 服务 Key。百度使用个人服务端 AK，需要开通地点检索、骑行路线规划和静态图。应用向对应平台验证凭据，并分别保存在本机。切换地图会结束当前导航，切回时保留该服务的最近目的地。百度搜索默认使用当前位置，也可填写城市进行区域搜索。选择电动车或自行车，搜索并点选目的地后，iOS 会在当前主题中展开导航区，Android 使用战机仪表显示导航。首页在设置完成后显示「设目的地」，导航期间显示「换地点」、剩余距离和预计用时。最近五个目的地保存在本机，可清空。投屏仍使用原有五寸仪表连接。

详情导航显示暗色街道、路线、转弯距离、路名、剩余里程和预计用时。关闭底图或底图不可用时显示雷达与已有路线。简易导航使用大折角箭头、下一个路口的距离和剩余里程。在「路线与显示偏好 → 地图模式」选择 2D 俯视、3D 倾斜视角或简易。三个模式共用中央车速和功率翼，缺少车辆功率时显示纵向 G 值。主题预览中开启模拟骑行即可查看示例路口。导航只显示画面。搜索与算路需要互联网；手机把起点、目的地或地图中心发给所选地图服务。Key 保存在系统钥匙串或 Android Keystore 保护的本地记录中。

## 汽车导航（免地图 Key）

iPhone 可在 DashX 的导航面板中，选择「路线类型 → 汽车导航（免 Key）」，再点路线类型下方的「启动本机 CarPlay」。公开 IPA 与 APK 均不含 MFi 认证材料。首次使用 iOS 本机 CarPlay 时，在「本机 CarPlay → 导入认证文件夹」选择包含自备 `certificate.p7b`、`leaf.cer` 和 `private.x963` 的文件夹，再填入 iPhone 当前 Wi-Fi。App 在本机验证配对材料并自动存入此 iPhone 的钥匙串。同一签名身份下，之后启动或更新可直接复用。启动后，在手机「驾车目的地」输入或搜索地点。点「规划驾车路线」并选择高德或百度，在对应地图 App 确认路线并开始导航，再回到 DashX。内嵌 CarPlay 画面仍可触控。点「完成」返回仪表预览，十一套主题均可在各自的导航区显示汽车导航。使用首页的「开始投屏到九号 5 寸仪表」按钮即可将仪表画面一起发送。实际运行需要支持本机 CarPlay 的 iPhone 和可使用钥匙串的签名。

iPhone 未启动 CarPlay 时，汽车导航使用苹果地图显示当前位置。Android 的巡航底图可选择服务商网页或 OpenStreetMap。Android 0.4.16 开始提供本机 CarLife 小窗，依赖手机提供兼容的车联组件，使用方式见 [Android 说明](android/README.md#汽车导航与本机-carlife)。电动车和自行车使用各服务单独保存的 Key 或 AK。

## iOS

- 支持运动霓虹、赛道遥测、极简高亮、宝马运动、超维引擎、流萤·萨姆、锋线竞速、动能竞速、超跑座舱、战机导航和曲速穿梭。点实时预览下方的主题名即可打开画廊，查看缩略图、搜索和收藏。可为每款主题单独选照片、GIF、视频或实况照片作为壁纸。
- 测速模式可选「仅 GPS」或「蓝牙＋GPS」，各款表盘的实时车速、极速和里程共用所选来源。投屏收到仪表对本次心跳的有效回复后开始计时，待机时暂停。九号仪表使用原厂时钟。
- 可从手机当前已连接的兼容 BLE 设备中选车。首次配对需要在车上按 P 键。原厂 V2 遥测按可用性展示电量、功率与一位小数的续航。不同固件是否支持精准续航字段，需要实车对照。

每套主题可独立设置动态氮气壁纸。检测到 NOS 释放时切换，释放结束后自动恢复普通壁纸。使用壁纸时，仪表文字按各自背后的明暗调整字色和描边。未设置氮气壁纸时，默认红光从仪表中央呈圆形扩散。手机预览和车机投屏都支持，模拟骑行可以预览切换。

打开 `ios/NinebotDashX.xcodeproj`，选择 `NinebotDashX` scheme 即可构建。安装发布页的 IPA 需要自行签名。详细配对方法、构建命令和回归测试见 [iOS 使用说明](ios/README.md)。

## Android

原生 Android 客户端支持十一款表盘实时预览、五寸 H.264 投屏、P 键配对、原厂电量/续航/功率读取和会话内自动重投。在「仪表网络」可选择 Wi-Fi Direct 仪表或普通 Wi-Fi。MMAX2 110P 的 Wi-Fi Direct 投屏待实车验证。详见 [Android 使用与构建说明](android/README.md)。

## 测速与应用更新

各主题的纵向 G 表按 0.05 G 分档。平滑后的幅度达到约 0.08 G 时显示加减速，回落到 0.04 G 时归零为 0.00 G。手机预览和五寸仪表使用同一读数。

iOS 在「设置 → 测速」切换，安卓在首页「测速模式」切换。默认「蓝牙＋GPS」在已认证的 V2 投屏会话中读取仪表车速（0x26，0.1 km/h）。低速优先蓝牙，GPS 在 24～25 km/h 之间时逐渐增加权重，连续有效定位达到 25 km/h 后使用 GPS。GPS 低于 23 km/h 持续 2 秒后回到蓝牙。蓝牙车速低于 0.5 km/h 时归零，1～2 km/h 的低速读数会正常显示。无有效蓝牙车速时使用可用的 GPS，并抑制静止漂移。具体车辆支持情况见「当前来源」。「仅 GPS」跳过蓝牙车速轮询，电量、续航和功率继续读取。

混合测速开启「车速灵敏度优化」时，手机检测到急刹会优先请求一次蓝牙车速。收到触发后请求的有效低速读数后，仪表跟随蓝牙，直到 GPS 追上或蓝牙读数失效。

「检查更新」分别检查应用版本与表盘资源。检测到新版 App 时显示该版本的 GitHub 发布页。仅表盘资源有变化时直接应用到手机预览和车机投屏，离线沿用上次成功更新的资源。设置入口在 iOS 的「设置 → 应用更新」和安卓首页。

表盘资源以 [theme-resources/v1/index.json](theme-resources/v1/index.json) 为准。发布资源时在 main 增加 revision，schema 保持 1。themes 下的键是内置主题的 ID，所有覆盖值均可省略。slots 按 848×480 画布上的原文字框起点定位，取最接近的整数。超跑座舱还支持 0～24 的 needleGlow。

每款主题可指定 wallpaperGIF，值为文件内容的 SHA-256 小写十六进制摘要。将动画保存为同目录的 `<摘要>.gif`（最大 4 MiB、1600×1200、120 帧、共 4800 万像素）。更新只下载尚未缓存的图片，全部验证后才激活新版本。用户选择的壁纸优先。要撤回资源改动，将之前的配置用更高 revision 发布。

发布者将 IPA、同一签名密钥签出的 APK 和更新源一起附到最新正式 Release。源文件由实际安装包生成：

```sh
python3 tools/make-update-source.py "$ipa" "$apk" --aapt "$ANDROID_HOME/build-tools/34.0.0/aapt" --output NinebotDashX-source.json
```

## 参考项目与致谢

| 项目 | 本项目中的用途 |
| --- | --- |
| [midi89888i/NinebotDashX](https://github.com/midi89888i/NinebotDashX) | iOS 工程基于此项目的 `e252ee9` 继续开发。 |
| [zyfzsi/NinebotDash](https://github.com/zyfzsi/NinebotDash/tree/v1.6.0) | 十款仪表的绘制、动效和响应式布局改编自 Fancy 的 v1.5.2（`6f69fda`）及 v1.6.0（`4ed3b90`），按 [GPL-3.0](LICENSES/NinebotDash-GPL-3.0.txt) 保留。DashX 提供地图和车辆数据，胎压告警参考 v1.6.0，流萤·萨姆沿用原版角色图层。 |
| [xmz28/CarWithin](https://github.com/xmz28/CarWithin) | iOS 本机 CarPlay 接收模块改编自 v1.0.6，来源与许可证见 `ios/CarWithinReceiver`。地图视频解码器改编自 v1.0.6 的 `App/TailingH264Decoder.swift`（源自 xmz28/ninebot_pro）。双端工程组织参考；Android 版复用提交 `2ae5355` 的 Five-inch UDP 协议、AVC 封装和 EGL 编码器输入实现（NinebotProtocol、Avc、GpuEncoderSurface）。 |
| [ZaNgVVB/carwithin](https://github.com/ZaNgVVB/carwithin) | iOS 上游注明的车辆 BLE 配对、认证及 ANT BMS 读取来源。 |
| [xmz28/ninebot_pro](https://github.com/xmz28/ninebot_pro) | 五寸仪表 UDP 视频分片与心跳协议。 |
| [shj56166/OpenNinebot](https://github.com/shj56166/OpenNinebot) | 原厂电池、胎压胎温和 V2 仪表车速（0x26）的遥测字段参考。 |
| [lswlc33/maibms](https://github.com/lswlc33/maibms) | ANT BMS 帧结构、校验和字段解析。MIT 声明保留在源文件及 LICENSES 目录。 |

DashX 自有代码采用 [GNU AGPL-3.0-only](COPYING)。第三方代码按各自许可保留，角色图层和标识等素材的权利归各自权利人所有。
