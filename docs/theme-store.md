# NinebotDashX 主题商店

在 App 的仪表主题列表里打开「主题商店」，下载并使用主题。已安装的主题保存在手机上。切回内置主题时，仍可从商店重新选择已下载的主题。更新目录后，商店会提示哪些已下载的主题有新版。

| 系统 | 编辑主题数据 | App 读取的发布目录 |
| --- | --- | --- |
| iOS | `theme-store-src/ios/` | `ios/NinebotDashX/NinebotThemes/store/v1/`、`store/v2/` 和 `store/v3/` |
| Android | `theme-store-src/android/` | `android/app/src/main/assets/theme-store/v1/`、`theme-store/v2/` 和 `theme-store/v3/` |

两个系统分别读取 GitHub `main` 分支下自己的 `index.json`，并从同目录的 `objects/` 下载带 SHA-256 的主题包。只更新一个平台时，在相应的源码目录操作。本地可运行 `python3 tools/theme_store.py --platform ios` 或 `python3 tools/theme_store.py --platform android` 生成预览目录。将源码提交到 `main` 后，「Sync Dash theme stores」会生成、校验并发布目录。手动运行「Validate theme stores」可从当前分支生成并下载两个平台的候选目录。

## 主题包 v1

主题包是 JSON，包含 `schema`、`id`、`title`、`subtitle`、`background` 和 `layers`。图层按声明顺序绘制，坐标为 848×480，`rect` 为 `[x,y,宽,高]`。颜色使用 `#RRGGBB`。优先把导航和读数放在原车状态栏及右上浮窗之外。主题包示例位于各平台的源码目录。

| 图层 | 可用字段 |
| --- | --- |
| `rect`、`ellipse` | 实心矩形、椭圆，可设 `opacity` |
| `arc` | 椭圆弧，`start` 以右侧为 0°，顺时针绘制 `sweep`；可设 `stroke` 和 `opacity`，可用 `key` 绑定 `speed` 或 `battery` |
| `pulse` | 扩张渐隐的椭圆轮廓，可设 `stroke`、`opacity` 和 `period`（秒） |
| `text` | 必填 `text`，可设 `size` 和 `align` |
| `value` | 必填 `key`，支持 `speed`、`speedUnit`、`power`、`duration`、`distance`、`battery`、`maxSpeed`、`averageSpeed`、`range`、`voltage`、`heading` |
| `tires`、`nos`、`navigation` | 调用 App 的胎压胎温、NOS、导航视口组件 |

每层都需要 `kind`、`rect` 和 `color`。一个主题最多 64 层，至少要有一层绑定车速的 `value`。`power` 使用 App 的 W/W% 设置，手机测速且无功率时使用纵向 G 值。轮胎读数、行驶时长和导航按 App 的数据源更新。自定义壁纸按主题 ID 保存。

首批五套主题以 NinebotDash v1.6.2 为来源。支持原绘制的客户端会对这五个已验证的主题包使用随 App 编译的原版布局与动效。原作者、源文件和改编日期记录在各主题的 `attribution`，上游许可与声明见 `theme-store-src/LICENSE` 和 `theme-store-src/NOTICE`。

## 主题包 v2

支持 v2 的客户端从各自的 `v2/index.json` 读取目录，可继续使用原有 v1 包。iOS Build 88 和 Android 0.4.23 具备 v2 渲染能力，早先的客户端读取原有 `v1/index.json`。风切线和星轨邮局从 v2 目录起可获取。

v2 包以 `paths` 存储原画和速度数字，支持移动、直线、二次曲线和闭合轮廓。`background` 在未使用壁纸时绘制，`layers` 保存原画、读数和联动组件的顺序。导航换位、功率刻度、W/W% 和 G 切换随实时数据更新。胎压胎温、氮气余量与红光、壁纸和导航由宿主 App 提供。生成器限制包体、路径和指令数量，下载后客户端会校验 SHA-256 并解析这些绘制数据。

## 主题包 v3

iOS Build 91 和 Android 0.4.24 从各自的 `v3/index.json` 读取目录，该目录收录本平台各版本可用的主题。iOS 和 Android 的 v3 源数据分别放在 `theme-store-src/ios/vector-v3/` 和 `theme-store-src/android/vector-v3/`。v3 可单独放置功率符号、数字与单位，设置上下分列的胎压胎温、NOS 发光余量条和导航区域。渐变与描边可分别配置常态、回收和氮气释放的颜色，氮气闪烁使用 App 的强度设置。

## GitHub 自动同步

「Sync Dash theme stores」每天北京时间 04:17 检查 `zyfzsi/NinebotDash` 最新的 `v主.次.修订` 稳定标签。也支持手动指定标签和试跑。它识别有主题声明的新 Swift 文件，并读取相邻的 `主题名.ios.dashx.json` 或 `主题名.android.dashx.json`。两个系统可各自提供布局，也可各自采用兼容的 `主题名.dashx.json`。转换验证通过后会分别写入对应主题商店并更新目录。App 内置主题继续从应用加载。

布局文件需要 `schema: 1`、`background` 和 `layers`，由上游主题声明提供 ID、名称及署名。`value` 的 `clock` 或 `time` 会接入行驶时长，`motorPower` 或 `longitudinalG` 会接入 DashX 的 W/W% 与 GPS 纵向 G。布局可在 `anchors` 里给缺少的 `duration`、`power`、`distance`、`battery`、`tires`、`nos` 或 `navigation` 指定显示区域，格式和相应图层一致，省略 `kind` 与 `key`。转换保留其余绘制层和位置。

风切线和星轨邮局由工作流从 Dash v1.6.3 的 Swift 源文件提取原画路径和绘制参数。规则位于 `tools/export_dash_vector_theme.py`，校验上游文件指纹，再生成 `theme-store-src/ios/vector/` 和 `theme-store-src/android/vector/` 下的数据及各自的 v2 商店目录。工作流通过校验后自行提交生成文件。

新上游主题也可提供 `主题名.dashx-v2.json`，或单独提供 `.ios.dashx-v2.json` 和 `.android.dashx-v2.json`。工作流读取 `schema: 2`、`paths`、`background`、`layers`、`navigation`，从主题声明补齐署名和名称。自动上架要求图层中提供车速、功率、胎压、氮气、骑行时长、里程及导航入口。

上游布局可提供 `主题名.ios.dashx-v3.json`、`主题名.android.dashx-v3.json` 或兼容双端的 `主题名.dashx-v3.json`。每端优先采用本平台的布局，然后在自己的 v3 目录优先显示同一主题的 v3 包。较早的客户端仍可从各自目录获取相应的 v2 或 v1 包。工作流也会把仓库各平台源码目录中的自制 v3 主题生成可下载文件。

报告中的 `needs_adaptation` 表示上游绘制需要新增或更新转换规则。新主题通过相应版本的转换和生成校验后，支持该版本的 App 刷新商店即可下载。
