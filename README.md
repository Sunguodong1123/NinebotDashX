# NinebotDashX

把骑行仪表投到九号电动自行车的五寸车机。手机端可以先用模拟骑行预览主题。iOS 版为 **2.6.12（构建 31）**，安卓测试版为 **0.1.1**。

[下载未签名 IPA](https://github.com/huajiaoshu520/NinebotDashX/releases/download/v2.6.12-build31/NinebotDashX-2.6.12-build31-unsigned.ipa) · [下载 Android APK](https://github.com/huajiaoshu520/NinebotDashX/releases/download/v2.6.12-build31/NinebotDashX-android-0.1.1.apk) · [全部版本](https://github.com/huajiaoshu520/NinebotDashX/releases)

## iOS

- 支持运动霓虹、赛道遥测、极简高亮、宝马运动、超维引擎、流萤·萨姆、锋线竞速、动能竞速、超跑座舱。可为每款主题单独选照片、GIF、视频或实况照片作为壁纸。
- 测速模式可选「仅 GPS」或「蓝牙＋GPS」，九款表盘的实时车速、极速和里程共用所选来源。投屏收到仪表对本次心跳的有效回复后开始计时，待机时暂停。顶部时钟与原厂状态栏同排。
- 可从手机当前已连接的兼容 BLE 设备中选车。首次配对需要在车上按 P 键。原厂 V2 遥测按可用性展示电量、功率与一位小数的续航。不同固件是否支持精准续航字段，需要实车对照。

打开 `ios/NinebotDashX.xcodeproj`，选择 `NinebotDashX` scheme 即可构建。安装发布页的 IPA 需要自行签名。详细配对方法、构建命令和回归测试见 [iOS 使用说明](ios/README.md)。

## Android

原生 Android 客户端支持九款表盘实时预览、五寸 H.264 投屏、P 键配对、原厂电量/续航/功率读取和会话内自动重投。APK 已通过构建与签名校验，遥测解析、计时规则与传输代码已有离线测试。MMAX2 110P 的安卓端实车兼容性待验证。详见 [Android 使用与构建说明](android/README.md)。

## 测速与应用更新

iOS 在「设置 → 测速」切换，安卓在首页「测速模式」切换。默认「蓝牙＋GPS」在已认证的 V2 投屏会话中读取仪表车速（0x26，0.1 km/h）。低速优先蓝牙，GPS 在 24～25 km/h 之间时逐渐增加权重，连续有效定位达到 25 km/h 后使用 GPS。GPS 低于 23 km/h 持续 2 秒后回到蓝牙。静止时抑制 0～1 km/h 的抖动。无有效蓝牙车速时使用可用的 GPS，具体车辆支持情况见「当前来源」。「仅 GPS」跳过蓝牙车速轮询，电量、续航和功率继续读取。

「检查更新」从同一个 GitHub 正式发布获取双端版本，手动检查时需要互联网。安卓下载 APK 后由系统安装。iOS 可以通过 SideStore 签名安装新版，也可以复制订阅地址。相同营销版本的构建升级可直接使用应用内的「用 SideStore 安装新版」。

[SideStore 订阅地址](https://github.com/huajiaoshu520/NinebotDashX/releases/latest/download/NinebotDashX-source.json)

发布者将 IPA、同一签名密钥签出的 APK 和更新源一起附到最新正式 Release。源文件由实际安装包生成：

```sh
python3 tools/make-update-source.py "$ipa" "$apk" --aapt "$ANDROID_HOME/build-tools/34.0.0/aapt" --output NinebotDashX-source.json
```

## 参考项目与致谢

| 项目 | 本项目中的用途 |
| --- | --- |
| [midi89888i/NinebotDashX](https://github.com/midi89888i/NinebotDashX) | iOS 工程基于此项目的 `e252ee9` 继续开发。 |
| [zyfzsi/NinebotDash](https://github.com/zyfzsi/NinebotDash) | 九款主题的布局、数据位置和动效参考了 1.3.8 的展示。仪表使用本项目的绘制代码，流萤主题使用原版角色图层。 |
| [xmz28/CarWithin](https://github.com/xmz28/CarWithin) | 双端工程组织参考；Android 版复用提交 `2ae5355` 的 Five-inch UDP 协议、AVC 封装和 EGL 编码器输入实现（NinebotProtocol、Avc、GpuEncoderSurface）。 |
| [ZaNgVVB/carwithin](https://github.com/ZaNgVVB/carwithin) | iOS 上游注明的车辆 BLE 配对、认证及 ANT BMS 读取来源。 |
| [xmz28/ninebot_pro](https://github.com/xmz28/ninebot_pro) | 五寸仪表 UDP 视频分片与心跳协议。 |
| [shj56166/OpenNinebot](https://github.com/shj56166/OpenNinebot) | 原厂电池和 V2 仪表车速（0x26）只读遥测字段的参考。 |
| [lswlc33/maibms](https://github.com/lswlc33/maibms) | ANT BMS 帧结构、校验和字段解析。MIT 声明保留在源文件及 LICENSES 目录。 |

代码采用 [GNU AGPL-3.0-only](COPYING)。第三方角色图层、标识等素材的权利归其各自权利人所有。
