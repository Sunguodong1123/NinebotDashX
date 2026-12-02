# NinebotDashX Android

用于九号五寸仪表的安卓版本，最低 Android 8.0。发布的 APK 使用开发测试签名。手机预览可离线运行。MMAX2 110P 上的首次 P 键配对、原厂遥测、锁屏出画以及断电恢复仍待安卓手机与实车联测。

1. 离车时可以切换十一款主题，打开「模拟骑行」可查看各量程、功率和动效。
2. 车上电后点击「选择车辆 / P 键配对」。列表包括手机目前已连接的 GATT 设备。新设备需要收到兼容的九号 V2 广播，保存过的车辆可按设备地址识别。车机提示就绪后短按车上的 P 键。配对记录加密保存在这台安卓手机。
3. 普通 Wi-Fi 仪表可先让手机接入仪表的无线网络，再点「开始投屏到九号 5 寸仪表」。如果仪表使用 Wi-Fi Direct，先点击开始投屏唤醒已配对的仪表，再到「仪表网络 → 选择 Wi-Fi Direct 仪表」选中自己的设备。Android 13 及以上版本会请求附近设备权限，较低版本需要精确位置权限。DashX 会记住所选设备，下次投屏时尝试自动加入。可在「仪表网络」切回普通 Wi-Fi。
4. 已选过 Wi-Fi Direct 仪表可点「一键重连 Wi-Fi Direct 仪表」，App 会重新搜索已保存的设备。若已有其他直连组，用户确认后才会切换。
5. 蓝牙配对、认证或唤醒失败时，可先在车机或「九号出行」开启投屏，再点 DashX 的「直接用仪表 Wi-Fi 投屏」。这个入口始终可选，并保留已保存的蓝牙配对。
6. 可开启「连上已选 Wi-Fi Direct 仪表时自动投屏」，默认关闭。DashX 在前台检测到选定仪表的直连组已获得地址后即可开始，投屏可在后台继续。手动停止后，同一连接不会重新触发自动投屏。会话内的断线重投可单独设置。

原厂 V2 轮询支持电量、带符号瓦数及一位小数的续航。默认读取常规续航，开启「精准续航通道」后使用该车型返回的对应字段。无回复或数据过期时显示「—」。手机不会用常规续航乘系数替代精准续航。

支持原厂胎压数据的车辆会在各主题原有的胎压位置显示前后轮压力与温度。离车时手机预览会显示胎压与胎温示例读数。支持 NOS 的车型会显示余量，释放时左右下方会闪红光。模拟骑行可复现氮气外圈和释放动效。已配对车辆投屏期间，DashX 会按画面亮度自动切换原厂状态栏配色。

首页的「测速模式」可选仅 GPS 或蓝牙＋GPS。「车速灵敏度优化」提供轻度、标准、激进三档，默认标准并记住选择。骑行计时从车机对当前投屏心跳的有效回复开始。

每款主题可保存独立照片、GIF 或静音循环视频壁纸。含可读取视频段的 Android 动态照片，以及 iPhone 实况照片导出的视频，也可用作动态壁纸。从首页「选择当前主题的氮气释放壁纸」可为当前主题保存另一张照片、GIF 或视频。检测到 NOS 释放时切换，释放结束后恢复普通壁纸。预览和五寸投屏共用壁纸画面。首页「投屏帧率」可选 12／15／20／25／30 FPS，默认 15 FPS，开始投屏前可调整。

「蚂蚁 BMS／小哈电池」可分别选择自己的设备。蚂蚁走独立 BLE 连接读取电量、电压、电流、功率和温度，小哈从所选设备的蓝牙广播读取电量。仪表电量按有效的原车 V2、蚂蚁、小哈依次选取。原车功率缺失时可用蚂蚁功率。投屏期间电池读取由投屏服务维持。

## 汽车导航与本机 CarLife

在「导航 → 汽车导航（免 Key）→ 本机 CarLife」选择手机提供的车联来源。手机内的可触控小窗接收系统 CarLife 画面。选好路线后，画面进入战机仪表左上角，并通过 DashX 的九号五寸连接输出。点击「完成」可返回 DashX，随时可重新打开小窗或停止 CarLife。

- **OPPO Car+** 使用手机系统自带的车联组件。CarWithin 上游曾验证 OPPO PHB110 与九号 KZ110 五寸。
- **小米 CarWith（实验）** 需要手机具备 CarWith 和小米版 CarLife 组件。可从系统 CarWith 的其他连接方式开启「百度 CarLife 无线连接」。
- **其他安卓手机（实验）** 在手机自身车联设置中开启兼容的本机 CarLife 无线连接，再由 DashX 尝试连接。不同型号和系统版本需分别验证。

这几个入口依赖手机的系统车联组件。高德、百度骑行导航沿用原有地图服务。

## 构建与验证

使用 JDK 17 和 Android SDK 34，在本目录执行 `./gradlew :app:assembleDebug`。成品位于 `app/build/outputs/apk/debug/app-debug.apk`。离线构建可使用仓库根目录的 `tools/build-android.sh`，需要 Android SDK Build Tools 和 Kotlin 编译器。已有相同 Gradle Wrapper 缓存时，脚本也可使用其中的 Kotlin 编译器。

## 从 Swift 同步安卓仪表主题

编辑 `ios/NinebotDashX/NinebotThemes/` 下的 Swift 绘制源码，再从仓库根目录运行以下命令。需要 Python 3.9 或更新版本。

```sh
python3 tools/sync_themes.py
python3 tools/sync_themes.py --check
```

脚本使用从 NinebotDash v1.6.0 适配的 Swift 子集转译器生成 Kotlin 主题，并从 iOS 的 `DashboardTheme` 清单和 `NinebotThemeRenderer` 绘制入口同步安卓主题列表和分发代码。新增矢量主题时，把 Swift 文件放在上述目录，登记 iOS 主题并将新条目追加在现有条目之后，再运行同步。安卓按原有位置读取已保存的主题选择。生成的 Kotlin 文件随源码提交。[上游转译工具](https://github.com/zyfzsi/NinebotDash/blob/v1.6.0/Tools/sync_themes.py)

绘制中可用 `// DASHX-ANDROID-WALLPAPER` 标记安卓壁纸的绘制层。胎压、NOS 等涉及平台接口的共享组件通过安卓侧适配代码接入。要确认源码和生成文件一致，单独运行 `--check` 即可。

## 离线回归

在本目录执行以下命令可测试骑行计时、零速滞回、遥测过期、胎压与状态栏配色、与 iOS 一致的认证消息测试向量、H.264 封装和五寸仪表 UDP 分片。

```sh
classes=$(mktemp -d)
src=app/src/main/java/app/ninebot/dash
javac -encoding UTF-8 -d "$classes" "$src/Ride.java" "$src/DashboardStatusTheme.java" "$src/OwnerSession.java" "$src/Avc.java" "$src/NinebotProtocol.java" "$src/AuxBatteryProtocol.java" tests/Regression.java tests/AuxBatteryProtocolRegression.java
java -cp "$classes" app.ninebot.dash.Regression
java -cp "$classes" app.ninebot.dash.AuxBatteryProtocolRegression
javac -encoding UTF-8 -d "$classes" "$src/AutoProjectionGate.java" tests/AutoProjectionRegression.java
java -cp "$classes" app.ninebot.dash.AutoProjectionRegression
```

`tools/export.py` 通过 macOS 版 Xcode 的 Mac Catalyst SDK 导出流萤·萨姆的表盘画面、数据层与文字位置，图层增量使用 libpng 裁切。导出结果已随源码提供，构建 APK 可直接使用。参考工程和许可证见[仓库首页](../README.md)。
