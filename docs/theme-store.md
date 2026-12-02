# NinebotDashX 主题商店

在 App 的仪表主题列表里打开「主题商店」，下载并使用主题。已安装的主题保存在手机上。切回内置主题时，仍可从商店重新选择已下载的主题。更新目录后，商店会提示哪些已下载的主题有新版。

| 系统 | 编辑主题数据 | App 读取的发布目录 |
| --- | --- | --- |
| iOS | `theme-store-src/ios/` | `ios/NinebotDashX/NinebotThemes/store/v1/` |
| Android | `theme-store-src/android/` | `android/app/src/main/assets/theme-store/v1/` |

两个系统分别读取 GitHub `main` 分支下自己的 `index.json`，并从同目录的 `objects/` 下载带 SHA-256 的主题包。只更新一个平台时，在相应的源码目录操作，再运行 `python3 tools/theme_store.py --platform ios` 或 `python3 tools/theme_store.py --platform android`。将源码和该平台生成的文件一同提交。工作流会校验生成结果。手动运行「Validate theme stores」也可从当前分支生成并下载两个平台的目录。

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

首批五套主题以 NinebotDash v1.6.2 为来源，使用 v1 图层重新排版。上游 Swift 自定义绘制逻辑需要先改编为商店数据。原作者、源文件和改编日期记录在各主题的 `attribution`，上游许可与声明见 `theme-store-src/LICENSE` 和 `theme-store-src/NOTICE`。
