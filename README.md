# NinebotDashX

把骑行仪表投到九号电动自行车的五寸车机。手机端可以先用模拟骑行预览主题。iOS 版为 **2.7.1（构建 34）**，安卓测试版为 **0.2.1**。

[下载最新版 IPA 和 APK](https://github.com/huajiaoshu520/NinebotDashX/releases/latest)

首页会检查 GitHub 新版本。更新卡片显示已安装版本和可下载版本，点「前往下载」打开对应 Release。点 × 只隐藏当前这次发布，设置里仍可手动检查。

## 高德骑行导航

首页打开「高德骑行导航」，点「去配置」验证并保存个人高德 Web 服务 Key，允许精确定位。选择电动车或自行车，搜索并点选目的地后，仪表自动切到「战机导航」。首页在设置完成后显示「设目的地」，导航期间显示「换地点」、剩余距离和预计用时。最近五个目的地保存在本机，可清空。点「结束导航」恢复出发前的主题。投屏仍使用原有五寸仪表连接。

详情导航显示暗色街道、路线、转弯距离、路名、剩余里程和预计用时。关闭底图或底图不可用时显示雷达与已有路线。简易导航使用大折角箭头、下一个路口的距离和剩余里程。两种模式共用中央车速和功率翼，缺少车辆功率时显示纵向 G 值。主题预览中开启模拟骑行即可查看示例路口。导航只显示画面。搜索与算路需要互联网；手机把起点、目的地或地图中心发给高德。Key 保存在系统钥匙串或 Android Keystore 保护的本地记录中。

## iOS

- 支持运动霓虹、赛道遥测、极简高亮、宝马运动、超维引擎、流萤·萨姆、锋线竞速、动能竞速、超跑座舱、战机导航。可为每款主题单独选照片、GIF、视频或实况照片作为壁纸。
- 测速模式可选「仅 GPS」或「蓝牙＋GPS」，各款表盘的实时车速、极速和里程共用所选来源。投屏收到仪表对本次心跳的有效回复后开始计时，待机时暂停。顶部时钟与原厂状态栏同排。
- 可从手机当前已连接的兼容 BLE 设备中选车。首次配对需要在车上按 P 键。原厂 V2 遥测按可用性展示电量、功率与一位小数的续航。不同固件是否支持精准续航字段，需要实车对照。

打开 `ios/NinebotDashX.xcodeproj`，选择 `NinebotDashX` scheme 即可构建。安装发布页的 IPA 需要自行签名。详细配对方法、构建命令和回归测试见 [iOS 使用说明](ios/README.md)。

## Android

原生 Android 客户端支持十款表盘实时预览、五寸 H.264 投屏、P 键配对、原厂电量/续航/功率读取和会话内自动重投。APK 已通过构建与签名校验，遥测解析、计时规则与传输代码已有离线测试。MMAX2 110P 的安卓端实车兼容性待验证。详见 [Android 使用与构建说明](android/README.md)。

## 测速与应用更新

iOS 在「设置 → 测速」切换，安卓在首页「测速模式」切换。默认「蓝牙＋GPS」在已认证的 V2 投屏会话中读取仪表车速（0x26，0.1 km/h）。低速优先蓝牙，GPS 在 24～25 km/h 之间时逐渐增加权重，连续有效定位达到 25 km/h 后使用 GPS。GPS 低于 23 km/h 持续 2 秒后回到蓝牙。静止时抑制 0～1 km/h 的抖动。无有效蓝牙车速时使用可用的 GPS，具体车辆支持情况见「当前来源」。「仅 GPS」跳过蓝牙车速轮询，电量、续航和功率继续读取。

「检查更新」分别检查应用版本与表盘资源。检测到新版 App 时显示该版本的 GitHub 发布页。仅表盘资源有变化时直接应用到手机预览和车机投屏，离线沿用上次成功更新的资源。设置入口在 iOS 的「设置 → 应用更新」和安卓首页。

表盘资源以 [theme-resources/v1/index.json](theme-resources/v1/index.json) 为准。发布资源时在 main 增加 revision，schema 保持 1。themes 下的键是九款内置主题的 ID，所有覆盖值均可省略。slots 按 848×480 画布上的原文字框起点定位，取最接近的整数。例如 `"slots":{"51,147":{"dx":2,"dy":0,"color":"FFFFFF"}}` 可移动超跑座舱的辅助表读数。相同机制适用于刻度文字。超跑座舱还支持 0～24 的 needleGlow（安卓在原有图层上叠加辉光）。

每款主题可指定 wallpaperGIF，值为文件内容的 SHA-256 小写十六进制摘要。将动画保存为同目录的 `<摘要>.gif`（最大 4 MiB、1600×1200、120 帧、共 4800 万像素）。更新只下载尚未缓存的图片，全部验证后才激活新版本。用户选择的壁纸优先。首次资源版本沿用九款主题原貌。要撤回资源改动，将之前的配置用更高 revision 发布。

发布者将 IPA、同一签名密钥签出的 APK 和更新源一起附到最新正式 Release。源文件由实际安装包生成：

```sh
python3 tools/make-update-source.py "$ipa" "$apk" --aapt "$ANDROID_HOME/build-tools/34.0.0/aapt" --output NinebotDashX-source.json
```

## 参考项目与致谢

| 项目 | 本项目中的用途 |
| --- | --- |
| [midi89888i/NinebotDashX](https://github.com/midi89888i/NinebotDashX) | iOS 工程基于此项目的 `e252ee9` 继续开发。 |
| [zyfzsi/NinebotDash](https://github.com/zyfzsi/NinebotDash) | 九款表盘参考 1.3.8 的布局与动效。战机导航参考 1.4.0/1.4.1 的公开交互说明，路线匹配与渲染独立实现。仪表使用本项目的绘制代码，流萤主题使用原版角色图层。 |
| [xmz28/CarWithin](https://github.com/xmz28/CarWithin) | 双端工程组织参考；Android 版复用提交 `2ae5355` 的 Five-inch UDP 协议、AVC 封装和 EGL 编码器输入实现（NinebotProtocol、Avc、GpuEncoderSurface）。 |
| [ZaNgVVB/carwithin](https://github.com/ZaNgVVB/carwithin) | iOS 上游注明的车辆 BLE 配对、认证及 ANT BMS 读取来源。 |
| [xmz28/ninebot_pro](https://github.com/xmz28/ninebot_pro) | 五寸仪表 UDP 视频分片与心跳协议。 |
| [shj56166/OpenNinebot](https://github.com/shj56166/OpenNinebot) | 原厂电池和 V2 仪表车速（0x26）只读遥测字段的参考。 |
| [lswlc33/maibms](https://github.com/lswlc33/maibms) | ANT BMS 帧结构、校验和字段解析。MIT 声明保留在源文件及 LICENSES 目录。 |

代码采用 [GNU AGPL-3.0-only](COPYING)。第三方角色图层、标识等素材的权利归其各自权利人所有。
