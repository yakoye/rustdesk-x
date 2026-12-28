# Windows → macOS 键盘预设（rc7）

2026-11-03。按用户最终需求，将选择器收敛为四项，不再提供 Jump 品牌预设。旧版 Jump 规则保持可导入、可编辑，名称归为“用户自定义”，不静默替换个人配置。旧版 Windows → macOS 的实际规则不变，现命名为“按照 Mac 习惯”。

## 修饰键对应

表中左右保持对应；例如左 Ctrl→左 Command，右 Ctrl→右 Command。Windows 键帽使用 Ctrl，Mac 目标使用 Control。

| Windows 实体键 | 直通（原 RustDesk 行为） | 按照 Windows 习惯（Ctrl+C/V） | 按照 Mac 习惯（Alt→Command） |
| --- | --- | --- | --- |
| 左／右 Ctrl | 左／右 Control ⌃ | 左／右 Command ⌘ | 左／右 Control ⌃ |
| 左／右 Win | 左／右 Command ⌘ | 左／右 Option ⌥ | 左／右 Option ⌥ |
| 左／右 Alt | 左／右 Option ⌥ | 左／右 Control ⌃ | 左／右 Command ⌘ |
| 左／右 Shift | 左／右 Shift | 左／右 Shift | 左／右 Shift |

“直通”默认关闭自定义映射，运行原来的输入路径。其下拉框显示“原始按键 → 左／右 Control、Command、Option、Shift”，不再只写含义不明的“原始按键”。选择器文字直接写明 Ctrl→Control／Win→Command／Alt→Option。

Windows 习惯中 Ctrl+C/V/X/A/Z/S/P/F 等自然变为 Command 对应组合；Mac 习惯中用 Alt+C/V 等发送 Command 组合。Windows 习惯下 Terminal 的 Control+C 使用 Alt+C；原来的右 Ctrl 保留 Control 的旧 Jump 配置仍可作为自定义使用。

## 编辑与导航

两个习惯预设共同设置：Home→Command+←（行首）、End→Command+→（行尾）；Shift+Home/End→Command+Shift+←/→；Ctrl+Home/End→Command+↑/↓；Ctrl+Shift+Home/End→Command+Shift+↑/↓。完整组合优先于单键映射。

Page Up／Page Down 默认发送 Mac 同名原生键；Delete 发送向前删除（Mac 键码 117），Backspace 发送退格（51）。它们不用中文“主页”等动作翻译冒充键帽名称。普通 Page Up/Down 的滚动、光标行为由 Mac 应用决定，不声称所有应用都和 Windows 相同。Insert 默认发送 Mac Help/Insert 原生键（114），Mac 文本系统没有通用的 Windows 插入／覆盖切换语义。

所有七个编辑导航键都可单独配置；Home、End、Page Up、Page Down 直接列出 Shift、Ctrl、Ctrl+Shift 组合编辑行。“添加组合键”可从来源键目录选择按键，组合 Ctrl／Win／Alt／Shift，再选择包含左右 Control／Command／Option／Shift 的 Mac 目标。目标可用组合，也可禁用；同一来源组合会替换而不重复添加。

下拉菜单中的 `Home（Mac 原生按键）` 与 `Command + ←（行首）` 是不同目标。用户旧配置保存了 Home→Home、End→End，所以会发送 Mac 原生键；升级保留这些自定义规则，需要重新选择习惯预设保存，或手动改成行首／行尾。

## Windows 习惯的完整组合覆盖

六项 Home／End 组合加以下 24 项，共 30 项，数据见 `flutter/test/fixtures/windows_habits_keyboard_mapping.json`。左右来源修饰键按家族匹配；显式组合使用目标左侧修饰键。

| Windows 输入 | Mac 目标 |
| --- | --- |
| Ctrl+Tab / Ctrl+Shift+Tab | Control+Tab / Control+Shift+Tab |
| Alt+Tab / Alt+Shift+Tab | Command+Tab / Command+Shift+Tab |
| Ctrl+Alt+Tab | Command+Tab |
| Alt+F4 / Ctrl+F4 | Command+Q / Command+W |
| Ctrl+Y | Command+Shift+Z |
| Ctrl+←/→/↑/↓ | Option+对应方向键 |
| Ctrl+Shift+←/→/↑/↓ | Option+Shift+对应方向键 |
| Ctrl+Backspace / Ctrl+Delete | Option+Backspace / Option+Delete |
| Ctrl+Insert / Shift+Insert | Command+C / Command+V |
| Ctrl+Page Up / Ctrl+Page Down | Control+Shift+Tab / Control+Tab |
| Alt+← / Alt+→ | Command+← / Command+→ |

Mac 习惯仅保留原有六项 Home／End 组合，不套用以上 Windows 组合。自定义可在任一预设基础上编辑。保存名称按实际规则识别，忽略启用开关和规则顺序，不另存容易与内容不一致的预设 ID。

## 生效条件与边界

仅适用于 Windows 主控→Mac 被控、原生输入源 1、有会话键盘权限。关闭／不支持时保留旧输入路径；AltGr 旁路和键状态引擎未改。Windows 系统保留键可能在发送前被拦截；Mac 应用可自定义快捷键。新增来源键需要 rc7 Windows 主控，不能只导入 JSON 到旧严格解析器。

没有改 Mac 被控端、桥接或通信协议；Mac 可继续使用 rc5。本次没有替换用户安装、修改用户当前配置或操作桌面。完整原生事件回归与 Mac 内存文本控件测试不等同于实际会话、IME／布局、VS Code／Xcode／浏览器／Terminal 的最终验收。
