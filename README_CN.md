# AlmaSnap — macOS 截图小工具（v0.1.2）

[English](README.md) | **简体中文**

轻量原生 macOS 菜单栏截图、标注、贴图与离线 OCR 工具。基于 Swift + ScreenCaptureKit + Vision 构建，纯本地离线运行，无任何网络请求或遥测。

## 界面预览

<p align="center">
  <a href="docs/assets/region-annotate.png"><img src="docs/assets/region-annotate.png" alt="AlmaSnap 区域选区与标注工具栏" width="100%"></a>
</p>
<p align="center">
  <a href="docs/assets/ocr-split.png"><img src="docs/assets/ocr-split.png" alt="AlmaSnap 离线 OCR 左图右文对照窗" width="92%"></a>
</p>
<p align="center">
  <a href="docs/assets/quick-settings.png"><img src="docs/assets/quick-settings.png" alt="AlmaSnap 快捷控制与快捷键设置" width="76%"></a>
</p>

## 快速开始

```bash
git clone https://github.com/zafda/AlmaSnap.git
cd AlmaSnap
./scripts/build_app.sh          # 生成 dist/AlmaSnap.app（优先使用本地签名证书，否则 ad-hoc 签名）
open dist/AlmaSnap.app          # 或双击 Finder 里的 dist/AlmaSnap.app
```

- **移入「应用程序」引导**：若从下载目录、桌面或其他临时路径直接启动 `.app`，会自动提示一键移入 `/Applications`（或 `~/Applications`）并清除隔离属性后重启，确保屏幕录制权限与登录自启稳定生效；菜单栏与设置/权限引导窗内也可随时点击移入。
- **首次运行未公证提示**：若获取到未公证（ad-hoc 签名）的 `.app` 包并在其他 Mac 上首次打开，可能会被 macOS Gatekeeper 拦截，可执行以下命令解除隔离属性后再打开：
  ```bash
  xattr -cr /Applications/AlmaSnap.app
  ```
- **权限引导**：首次启动若未授予**屏幕录制权限**，会自动弹出置顶的**权限引导窗**，实时展示屏幕录制与辅助功能授权状态；点击「去设置」前往系统设置开启权限后，点击「已授权，重启生效」即可完成引导并打开控制面板。
- **双击修饰键触发**：如需在所有 App 中使用**双击 `⌘` 触发截图**，在系统设置中开启 **辅助功能** 权限即可（勾选后自动生效，无需重启）；未授权时仍可直接使用传统组合键 `⌥⇧A` 触发。

> 开发期也可以直接从终端运行二进制 `./dist/AlmaSnap.app/Contents/MacOS/AlmaSnap`，它会继承终端的权限授权。

启动后菜单栏出现取景框图标（不占 Dock），再次打开 `AlmaSnap.app` 会弹出快捷控制与快捷键设置窗口。

## 使用

| 操作 | 快捷键 / 方式 |
|---|---|
| 区域截图 | 默认 **双击 `⌘`**（可在菜单栏切换左/右 `⌘`、`⌥`、`⌃`、`⇧` 或关闭）或 **`⌥⇧A`**（均可在「快捷键设置…」自定义） |
| 全屏截图并复制 | **`⌥⇧⌘A`**（可自定义，或点菜单栏） |
| 从剪贴板贴图 | **`⌥⇧V`**（可自定义，或点菜单栏）→ 直接将剪贴板里的图片置顶浮出（仅支持图片，跳过截图暗幕，无需录屏权限） |
| 外部触发（Raycast / BTT / 快捷指令） | `open almasnap://capture`（区域截图） / `open almasnap://fullscreen`（全屏截图） / `open almasnap://pin`（剪贴板贴图） |
| 选区（自动识窗 / 拖选） | 移动鼠标自动高亮悬停窗口，**单击**直接选中整窗；或按住拖动自由框选，实时显示 `宽 × 高`（像素）+ 放大镜（8 倍 + 十字 + HEX 色值 + 坐标） |
| 锁定与二次调整选区 | 松开鼠标（或单击选窗）锁定选区并出现工具栏；锁定后可拖动选区移动位置，或拖拽四边/四角手柄微调选区范围 |
| 取消 | **Esc** / 右键 / 工具栏 ✕ |
| 矩形 / 椭圆 / 箭头 / 画笔 / 马赛克 / 文字 / 序号 | 工具栏图标，或单键：`R` / `O` / `A` / `P` / `M` / `T` / `N`（箭头为锥形箭头，序号为自动递增编号圆标） |
| 标注二次编辑 | 点击已有标注（矩形 / 椭圆 / 箭头 / 画笔 / 文字 / 序号）可拖动移动；矩形 / 椭圆可拖拽边角缩放；箭头可拖拽首尾端点；文字可再次点击行内编辑 |
| 换颜色 | 工具栏 6 个色块（`#FA5151` 红、黄、蓝、绿、白、黑） |
| 换线宽 | 工具栏线宽按钮（小 `2 pt` / 中 `4 pt` / 大 `6 pt`，默认中档，@2x 下对应 `4 / 8 / 12 px`） |
| 撤销 / 重做 | **⌘Z** / **⇧⌘Z**（或工具栏按钮） |
| 复制到剪贴板 | **Enter** 或 **⌘C** 或双击选区 或 点击选区外 |
| 保存图片 | **⌘S** 或工具栏保存图标 → 弹出原生 Save 面板自选保存目录与格式（默认 `Desktop` / 记忆上次目录、`PNG (*.png)`、`AlmaSnap_YYYY-MM-DD_HHmmss_SSS@2x.png`），确认后写入并退出截图模式，取消则返回继续标注 |
| 贴图（钉在屏幕上） | 工具栏图钉 或 `D`（⌘D）→ 置顶浮窗，可拖动、边角拖拽等比缩放、滚轮/双指缩放、悬停关闭按钮；双击 / Esc 关闭；右键：复制 / 保存 / 关闭 |
| 提取文字 OCR | 工具栏文字识别 或 `I` → 左图右文双栏对照窗（左图支持缩放/点击框线复制单行，右栏可编辑/合并换行/复制全部；后台独立子进程执行识别以降低常驻内存） |
| 登录时自动启动 | 菜单栏 → 登录时自动启动（原生 `SMAppService` 登录项） |
| 打开上次保存目录 | 菜单栏 → 打开上次保存目录 |
| 关于 AlmaSnap | 菜单栏 → 关于 AlmaSnap…（查看版本、作者信息，支持一键复制版本号） |

文字工具：点一下选区放置输入框 → 输入（支持标准 `⌘C / ⌘V / ⌘X / ⌘A / ⌘Z` 编辑快捷键）→ Enter 提交，Esc 取消。

## 文档

- [`docs/SPEC.md`](docs/SPEC.md) — 功能与交互规格
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — 模块结构、坐标契约与工程约束
- [`docs/TESTING.md`](docs/TESTING.md) — 测试套件覆盖与 E2E 验证指南
- [`docs/TODO.md`](docs/TODO.md) — v0.1.2+ 待办事项与边界优化清单
- [`CHANGELOG.md`](CHANGELOG.md) — 版本发布记录
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — 贡献指南与本地开发签名说明

## 测试

```bash
swift test            # 单元测试（几何、多屏坐标、标注渲染与编辑、窗口探测、导出、OCR、触发配置与引导、UI 回归）
./Tests/e2e.sh        # 实机桌面 E2E（需解锁桌面与权限）：热键→拖选→画矩形→撤销→复制→保存→Esc
```

## 已知边界（v0.1.2 不做）

录屏、滚动长截图、云上传、翻译、贴图旋转、Intel Mac（`x86_64`，`v0.1.2` 默认仅构建 Apple Silicon `arm64`，Universal 通用包规划详见 [`docs/TODO.md`](docs/TODO.md)）。

## 开源协议

[MIT](LICENSE) © 2026 zafda
