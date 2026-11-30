# NinebotDashX Android

用于九号五寸仪表的安卓测试版，最低 Android 8.0。发布的 APK 使用开发测试签名。手机预览可离线运行。MMAX2 110P 上的首次 P 键配对、原厂遥测、锁屏出画以及断电恢复仍待安卓手机与实车联测。

1. 离车时可以打开「模拟骑行」切换九款主题，查看各量程和功率变化。
2. 车上电后点击「选择车辆 / P 键配对」。列表包括手机目前已连接的 GATT 设备。新设备需要收到兼容的九号 V2 广播，保存过的车辆可按设备地址识别。车机提示就绪后短按车上的 P 键。配对记录加密保存在这台安卓手机。
3. 普通 Wi-Fi 仪表可先让手机接入仪表的无线网络，再点「开始投屏到九号 5 寸仪表」。如果仪表使用 Wi-Fi Direct，先点击开始投屏唤醒已配对的仪表，再到「仪表网络 → 选择 Wi-Fi Direct 仪表」选中自己的设备。Android 13 及以上版本会请求附近设备权限，较低版本需要精确位置权限。DashX 会记住所选设备，下次投屏时尝试自动加入。可在「仪表网络」切回普通 Wi-Fi。
4. 安卓前台服务在通知中提供停止按钮。自动重投仅在用户已启动的会话中运行。安卓系统停止应用、用户停止会话或手机重启后需要重新开始。

原厂 V2 轮询支持电量、带符号瓦数及一位小数的续航。默认读取常规续航，开启「精准续航通道」后使用该车型返回的对应字段。无回复或数据过期时显示「—」。手机不会用常规续航乘系数替代精准续航。

支持原厂胎压数据的车辆会在仪表上显示前后轮压力与温度。离车时手机预览标注「胎压示例」。已配对车辆投屏期间，DashX 会按画面亮度自动切换原厂状态栏配色。

首页的「测速模式」可选仅 GPS 或蓝牙＋GPS。骑行计时从车机对当前投屏心跳的有效回复开始。

每款主题可保存独立照片或 GIF 壁纸。安卓使用 iOS 构建 30 导出的仪表图层，按实时数值选择刻度，并用安卓字体绘制读数。两端文字字形和部分动画会有差异。iOS 版还支持视频与实况照片壁纸、ANT BMS、小哈电池以及七寸投屏路径。

## 构建与验证

使用 JDK 17 和 Android SDK 34，在本目录执行 `./gradlew :app:assembleDebug`。成品位于 `app/build/outputs/apk/debug/app-debug.apk`。也可以在仓库根目录使用 `tools/build-android.sh` 在离线环境用 Android SDK Build Tools 打包。

在本目录执行以下命令可测试骑行计时、零速滞回、遥测过期、胎压与状态栏配色、与 iOS 一致的认证消息测试向量、H.264 封装和五寸仪表 UDP 分片。

```sh
classes=$(mktemp -d)
src=app/src/main/java/app/ninebot/dash
javac -encoding UTF-8 -d "$classes" "$src/Ride.java" "$src/DashboardStatusTheme.java" "$src/OwnerSession.java" "$src/Avc.java" "$src/NinebotProtocol.java" tests/Regression.java
java -cp "$classes" app.ninebot.dash.Regression
```

`tools/export.py` 通过 macOS 版 Xcode 的 Mac Catalyst SDK 导出表盘画面、数据层与文字位置，图层增量使用 libpng 裁切。导出结果已随源码提供，构建 APK 可直接使用。参考工程和许可证见[仓库首页](../README.md)。
