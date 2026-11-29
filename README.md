# NinebotDashX

把骑行仪表投到九号电动自行车的五寸车机。手机端可以先用模拟骑行预览主题。iOS 版为 **2.6.12（构建 30）**，安卓测试版为 **0.1.0**。

[下载未签名 IPA](https://github.com/huajiaoshu520/NinebotDashX/releases/download/v2.6.12-build30/NinebotDashX-2.6.12-build30-unsigned.ipa) · [下载 Android APK](https://github.com/huajiaoshu520/NinebotDashX/releases/download/v2.6.12-build30/NinebotDashX-android-0.1.0.apk) · [全部版本](https://github.com/huajiaoshu520/NinebotDashX/releases)

## iOS

- 支持运动霓虹、赛道遥测、极简高亮、宝马运动、超维引擎、流萤·萨姆、锋线竞速、动能竞速、超跑座舱。可为每款主题单独选照片、GIF、视频或实况照片作为壁纸。
- 手机 GPS 和运动传感器提供车速。投屏收到仪表对本次心跳的有效回复后开始计时，待机时暂停。顶部时钟与原厂状态栏同排。
- 可从手机当前已连接的兼容 BLE 设备中选车。首次配对需要在车上按 P 键。原厂 V2 遥测按可用性展示电量、功率与一位小数的续航。不同固件是否支持精准续航字段，需要实车对照。

打开 `ios/NinebotDashX.xcodeproj`，选择 `NinebotDashX` scheme 即可构建。安装发布页的 IPA 需要自行签名。详细配对方法、构建命令和回归测试见 [iOS 使用说明](ios/README.md)。

## Android

原生 Android 客户端支持九款表盘实时预览、五寸 H.264 投屏、P 键配对、原厂电量/续航/功率读取和会话内自动重投。APK 已通过构建与签名校验，遥测解析、计时规则与传输代码已有离线测试。MMAX2 110P 的安卓端实车兼容性待验证。详见 [Android 使用与构建说明](android/README.md)。

## 参考项目与致谢

| 项目 | 本项目中的用途 |
| --- | --- |
| [midi89888i/NinebotDashX](https://github.com/midi89888i/NinebotDashX) | iOS 工程基于此项目的 `e252ee9` 继续开发。 |
| [zyfzsi/NinebotDash](https://github.com/zyfzsi/NinebotDash) | 九款主题的布局、数据位置和动效参考了 1.3.8 的展示。仪表使用本项目的绘制代码，流萤主题使用原版角色图层。 |
| [xmz28/CarWithin](https://github.com/xmz28/CarWithin) | 双端工程组织参考；Android 版复用提交 `2ae5355` 的 Five-inch UDP 协议、AVC 封装和 EGL 编码器输入实现（NinebotProtocol、Avc、GpuEncoderSurface）。 |
| [ZaNgVVB/carwithin](https://github.com/ZaNgVVB/carwithin) | iOS 上游注明的车辆 BLE 配对、认证及 ANT BMS 读取来源。 |
| [xmz28/ninebot_pro](https://github.com/xmz28/ninebot_pro) | 五寸仪表 UDP 视频分片与心跳协议。 |
| [shj56166/OpenNinebot](https://github.com/shj56166/OpenNinebot) | 原厂电池只读遥测字段的参考。 |
| [lswlc33/maibms](https://github.com/lswlc33/maibms) | ANT BMS 帧结构、校验和字段解析。MIT 声明保留在源文件及 LICENSES 目录。 |

代码采用 [GNU AGPL-3.0-only](COPYING)。第三方角色图层、标识等素材的权利归其各自权利人所有。
