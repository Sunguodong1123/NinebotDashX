# NinebotDashX Android

用于九号五寸仪表的安卓测试版，最低 Android 8.0。发布的 APK 使用开发测试签名。手机预览可离线运行。MMAX2 110P 上的首次 P 键配对、原厂遥测、锁屏出画以及断电恢复仍待安卓手机与实车联测。

1. 离车时可以切换十一款主题，打开「模拟骑行」可查看各量程、功率和动效。
2. 车上电后点击「选择车辆 / P 键配对」。列表包括手机目前已连接的 GATT 设备。新设备需要收到兼容的九号 V2 广播，保存过的车辆可按设备地址识别。车机提示就绪后短按车上的 P 键。配对记录加密保存在这台安卓手机。
3. 普通 Wi-Fi 仪表可先让手机接入仪表的无线网络，再点「开始投屏到九号 5 寸仪表」。如果仪表使用 Wi-Fi Direct，先点击开始投屏唤醒已配对的仪表，再到「仪表网络 → 选择 Wi-Fi Direct 仪表」选中自己的设备。Android 13 及以上版本会请求附近设备权限，较低版本需要精确位置权限。DashX 会记住所选设备，下次投屏时尝试自动加入。可在「仪表网络」切回普通 Wi-Fi。
4. 已选过 Wi-Fi Direct 仪表可点「一键重连 Wi-Fi Direct 仪表」，App 会重新搜索已保存的设备。若已有其他直连组，用户确认后才会切换。
5. 蓝牙配对、认证或唤醒失败时，可先在车机或「九号出行」开启投屏，再点 DashX 的「直接用仪表 Wi-Fi 投屏」。这个入口始终可选，并保留已保存的蓝牙配对。
6. 可开启「连上已选 Wi-Fi Direct 仪表时自动投屏」，默认关闭。DashX 在前台检测到选定仪表的直连组已获得地址后即可开始，投屏可在后台继续。手动停止后，同一连接不会重新触发自动投屏。会话内的断线重投可单独设置。

原厂 V2 轮询支持电量、带符号瓦数及一位小数的续航。默认读取常规续航，开启「精准续航通道」后使用该车型返回的对应字段。无回复或数据过期时显示「—」。手机不会用常规续航乘系数替代精准续航。

支持原厂胎压数据的车辆会在各主题原有的胎压位置显示前后轮压力与温度。离车时手机预览标注「胎压示例」。支持 NOS 的车型会显示余量，释放时左右下方会闪红光。模拟骑行可复现氮气外圈和释放动效。已配对车辆投屏期间，DashX 会按画面亮度自动切换原厂状态栏配色。

首页的「测速模式」可选仅 GPS 或蓝牙＋GPS。「车速灵敏度优化」提供轻度、标准、激进三档，默认标准并记住选择。骑行计时从车机对当前投屏心跳的有效回复开始。

每款主题可保存独立照片或 GIF 壁纸。安卓使用 NinebotDash v1.6.0 的 Kotlin 绘制代码渲染同步主题、动效及骑行导航布局，流萤·萨姆沿用已有仪表图层。iOS 版还支持视频与实况照片壁纸、ANT BMS、小哈电池以及七寸投屏路径。

## 构建与验证

使用 JDK 17 和 Android SDK 34，在本目录执行 `./gradlew :app:assembleDebug`。成品位于 `app/build/outputs/apk/debug/app-debug.apk`。离线构建可使用仓库根目录的 `tools/build-android.sh`，需要 Android SDK Build Tools 和 Kotlin 编译器。已有相同 Gradle Wrapper 缓存时，脚本也可使用其中的 Kotlin 编译器。

在本目录执行以下命令可测试骑行计时、零速滞回、遥测过期、胎压与状态栏配色、与 iOS 一致的认证消息测试向量、H.264 封装和五寸仪表 UDP 分片。

```sh
classes=$(mktemp -d)
src=app/src/main/java/app/ninebot/dash
javac -encoding UTF-8 -d "$classes" "$src/Ride.java" "$src/DashboardStatusTheme.java" "$src/OwnerSession.java" "$src/Avc.java" "$src/NinebotProtocol.java" tests/Regression.java
java -cp "$classes" app.ninebot.dash.Regression
javac -encoding UTF-8 -d "$classes" "$src/AutoProjectionGate.java" tests/AutoProjectionRegression.java
java -cp "$classes" app.ninebot.dash.AutoProjectionRegression
```

`tools/export.py` 通过 macOS 版 Xcode 的 Mac Catalyst SDK 导出流萤·萨姆的表盘画面、数据层与文字位置，图层增量使用 libpng 裁切。导出结果已随源码提供，构建 APK 可直接使用。参考工程和许可证见[仓库首页](../README.md)。
