<div align="center">
  <img src="docs/assets/cliptern.png" alt="" width="104">
  <h1>Cliptern</h1>
  <p><strong>适用于 macOS 的免费开源剪贴板管理器</strong><br>
  按 <kbd>⇧⌘V</kbd>，在屏幕底部浏览复制过的内容。</p>
  <p>
    <a href="https://github.com/iwitaly/Cliptern/releases/download/v3.1.3/Cliptern-3.1.3.dmg"><strong>下载 Mac 版</strong></a> ·
    <a href="#安装">Homebrew</a> ·
    <a href="https://github.com/iwitaly/Cliptern/releases">版本记录</a> ·
    <a href="README.md">English</a>
  </p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/shelf-dark.png">
  <img src="docs/assets/shelf-light.png" alt="Cliptern 面板示例，显示来自预览、备忘录、Safari 和文本编辑的四张卡片" width="100%">
</picture>

用 Cliptern 找回早上复制的链接、粘贴纯文本，或一次选中多条记录，逐个填入表单。卡片会显示内容预览和可识别的来源应用。剪贴板历史保存在本机。

## 安装

支持 macOS 14 及以上版本，兼容 Apple 芯片和 Intel 处理器。请选择一种安装方式。

**Homebrew**

```sh
brew install --cask iwitaly/tap/cliptern
```

**磁盘映像**

[下载 Cliptern 3.1.3](https://github.com/iwitaly/Cliptern/releases/download/v3.1.3/Cliptern-3.1.3.dmg)，打开 DMG，将 **Cliptern** 拖到「应用程序」文件夹，然后推出磁盘映像。

> [!IMPORTANT]
> 公开版本采用临时签名（ad hoc），未经 Apple 公证。macOS 可能会阻止首次启动。如果你之前使用个人证书签名的 Maccy Extended，请[原地更新](docs/BUILDING.md)，以保留签名身份并避免重复安装。

<details>
<summary>校验下载文件和更新应用</summary>

将 [SHA-256 校验文件](https://github.com/iwitaly/Cliptern/releases/download/v3.1.3/Cliptern-3.1.3.dmg.sha256) 与 DMG 放在同一文件夹中，在该目录运行以下命令。

```sh
shasum -a 256 -c Cliptern-3.1.3.dmg.sha256
```

如果看到 `Cliptern-3.1.3.dmg: OK`，说明文件与发布的校验值一致。若系统阻止打开应用，请仅在信任来源时前往「系统设置 → 隐私与安全性」允许打开。

用 Homebrew 安装的用户可运行 `brew upgrade --cask iwitaly/tap/cliptern` 更新。手动安装的用户可退出 Cliptern，下载[最新版本](https://github.com/iwitaly/Cliptern/releases/latest)，替换「应用程序」中的旧版本。

</details>

## 首次使用

1. 从「应用程序」打开 **Cliptern**，菜单栏会出现应用图标。
2. 依次复制两段文字，将光标移到需要粘贴的位置，按 **⇧⌘V**。
3. 用 **←** 或 **→** 选中较早复制的内容。按 **Return** 粘贴，或按 **Shift + Return** 粘贴纯文本。

如果目标应用中没有出现文字，可按 **⌘V** 手动粘贴。要启用自动粘贴，请从目标应用打开面板，选择 **Enable auto-paste…**。

- 在 macOS 27.3 及以上版本中，前往「系统设置 → 隐私与安全性 → System & App Protection Override」，只允许 Cliptern 控制你需要自动粘贴的应用。
- 在更早的版本中，前往「隐私与安全性 → 辅助功能」。

## 一次粘贴多条记录

按住 **Shift** 并使用方向键连续选择，或按住 **⌘** 依次点选卡片。卡片上的数字表示粘贴顺序。

- **合并粘贴**。按 **Return** 一次粘贴所有选中的内容。多段文字默认用换行符分隔，可在 **Settings → General → Join text clips** 中改为空格或逗号。
- **逐项填写表单**。按填写顺序选中姓名、邮箱和地址，按 **⇧⌘C** 启动粘贴队列。每到一个输入框按一次 **⌘V**，再按 **Tab** 切换到下一个输入框。

粘贴队列需要「输入监控」权限才能在其他应用中识别 **⌘V**。复制新内容或闲置五分钟后，队列会停止。用 **Return** 合并粘贴无需此权限。

## 常用快捷键

| 按键 | 操作 |
| --- | --- |
| **⇧⌘V** | 打开或关闭面板 |
| **←** / **→** | 浏览历史记录 |
| **⌘F** 或直接输入 | 搜索 |
| **空格** | 浏览时打开或关闭大图预览 |
| **Return** 或双击 | 默认保留格式粘贴 |
| **Shift + Return** | 默认粘贴纯文本 |
| **⌘1** 至 **⌘9** | 粘贴对应编号的卡片 |
| **⌘C** 或 **⌥Return** | 仅复制选中内容 |
| **Shift + 方向键** 或 **⌘ + 点按** | 选择多张卡片 |
| **⇧⌘C** | 将选中的两条或更多记录加入粘贴队列 |
| **⌫ 退格键** | 浏览时删除选中的卡片，在输入框内删除文字 |
| **⌘Z** | 面板打开时撤销上一次删除，可一次恢复多张卡片（3.1.2 及以上版本） |
| **⇧⌘N** | 新建收藏板 |
| **⌘,** | 打开设置 |
| **Esc** | 关闭预览、清除搜索或关闭面板 |

在 **Settings → General → Paste format** 中可以更改默认格式。按住 **Shift** 即可临时切换格式。在 **Settings → Appearance** 中可选择浅色、深色或跟随系统。

## 隐私与历史记录

**Settings → Privacy → Ignore passwords** 默认开启，会忽略可识别为来自 Apple 密码、1Password 等受支持密码管理器的内容。以普通文本形式复制的密码仍有可能被保存。标记为隐藏的内容始终会被忽略。

默认最多保留 999 条未固定的记录，不限保存时间。可在 **Settings → History** 中选择 7、30 或 90 天。缩短期限可能立即删除旧记录。已固定的记录不受这两项限制。

## 项目与致谢

Cliptern 是独立维护的 [Maccy](https://github.com/p0deje/Maccy) 分支，感谢原作者 [Alex Rodionov](https://github.com/p0deje) 和[所有贡献者](https://github.com/p0deje/Maccy/graphs/contributors)。Cliptern 沿用 Maccy Extended 的历史记录和设置，与原版 Maccy 分开存储。

[构建指南](docs/BUILDING.md) · [MIT 许可证](LICENSE)
