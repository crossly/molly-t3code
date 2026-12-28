# 茉莉 T3Code（Molly T3Code）图标视觉与工程规范

本规范延续 **茉莉系列（茉莉浏览器 · 茉莉音乐 · 茉莉 T3Code）** 的统一视觉血脉，确立以 **「深靛板岩 × 素烧羊脂白瓷 T3 × 新鲜茉莉花苞与嫩叶」** 为核心的品牌识别体系。

---

## 一、设计语言与造型规范

1. **同系列品牌基因**：
   - 沿用茉莉系列「哑光温润羊脂白瓷主体 + 鲜活自然茉莉绿叶点睛 + 柔和棚拍漫反射柔光」的标志性立体质感（彻底去廉价玻璃反光与生硬霓虹描边）。
2. **主体识别（T3 雕塑字标）**：
   - 居中雕琢极具衬线张力与温润倒角的 **`T3`** 立体白瓷主体，象征多智能体编排与工程级代码生产力；
   - 两片叶脉清晰的春芽绿叶与一朵含苞待放的洁白茉莉花苞自然缠绕在 `T` 与 `3` 的交汇转折处，赋予开发工具难得的轻盈、克制与生命力。
3. **视觉占比基准**：
   - 主体雕塑外接视觉宽度校准至画布约 **72%–75%**，四周保留均衡呼吸留白，确保在 HarmonyOS 桌面圆角矩形裁切、多任务卡片以及小尺寸通知图标下清晰锐利。

---

## 二、色彩体系

| 层级 | 色值参考 | 应用场景 |
| :--- | :--- | :--- |
| **深靛板岩底（Deep Jasmine Indigo）** | `#34397A` → `#2B3069` | 图标背景微渐变、深色宣传海报主基调 |
| **羊脂白瓷（Matte Porcelain）** | `#F9F8F4`（柔影 `#D8D6CE`） | T3 主体字标、浅色商店横幅卡片面 |
| **茉莉嫩叶绿（Jasmine Leaf）** | `#7AC142` → `#3D8B37` | 花叶点睛、连接在线 / 任务完成 / 权限安全态 |
| **T3 强调蓝（Accent Blue）** | 浅 `#2563EB` / 深 `#60A5FA` | 默认交互高亮色（同时支持设置页切换靛紫 / 茉莉绿主题） |

---

## 三、HarmonyOS 分层图标资产清单

| 文件路径 | 用途 |
| :--- | :--- |
| `assets/molly_t3_icon.png` | `1024 × 1024` 高清母图（商店、README 与宣传物料） |
| `assets/icon.svg` | 轻量矢量品牌标识 |
| `AppScope/resources/base/media/background.png` | HarmonyOS 分层图标背景层（深靛板岩微渐变） |
| `AppScope/resources/base/media/foreground.png` | HarmonyOS 分层图标前景层（白瓷 T3 + 茉莉花叶 + 柔影） |
| `AppScope/resources/base/media/layered_image.json` | HarmonyOS 自适应桌面视差分层图标配置 |
| 鸿蒙原生 `sys.symbol` 系统符号 | 自动压缩（`arrow_down_right_and_arrow_up_left`）与官方 4 档权限（`lock` / `pencil_line` / `checkmark_shield` / `bolt_shield`），全量 API 12 原生内置 |
