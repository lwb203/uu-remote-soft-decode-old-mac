# uu-remote-soft-decode-old-mac

Fix **corrupted / blocky / torn picture** (花屏) when using **Windows UU Remote (UU远程 / GameViewer)** to control an **old Mac** (macOS, e.g. an older Mac mini), by switching the Windows controller to **software video decoding** through its own built-in configuration switches.

> 中文简介：在 Windows 上用 UU 远程连接**旧款 Mac**（如老 Mac mini）时画面花屏（色块、条纹、残影错位），但用 VNC / 向日葵却正常。本工具通过 UU 客户端 `streamer.dll` 自带的官方配置项（`force_software_decoder` / `disable_dxva`）强制 Windows 主控端改用软件解码，不改任何 exe/dll、不改签名、不涉及账号/会员权益；带备份和一键还原。

## 症状

- 用 UU 远程连接**旧款 Mac 被控端**时，远程画面花屏、绿块/灰块、条纹、残影错位，**码率和延迟看起来都正常**
- 往往在 **1080P/2K + 30/60fps** 时明显，降低帧率或分辨率可能减轻
- 同一台旧 Mac 用 **VNC / 向日葵 / 其他远控** 完全不花屏（说明被控端抓屏与编码正常）
- 主控端常见环境：Intel Arc 核显 + 虚拟显示器驱动（如 UU 自己的 *GameViewer Virtual Display Adapter*、向日葵 *OrayIddDriver* 等）同时存在时，DXVA / 硬件解码容易输出坏帧

## 原理

`bin\streamer.dll` 启动时读取 `bin\streamer-config.json`，其中已有官方支持的规则字段，例如自带的 `disable_h265_codec`。它同样识别：

| 字段 | 含义 |
|---|---|
| `force_software_decoder` | 强制使用软件解码（FFmpeg），绕开 DXVA / NVDEC / OneVPL 等硬解路径 |
| `disable_dxva` | 禁用 DXVA 硬解 |

本工具给这两项各加一条规则：

```json
{
  "enable": true,
  "roles": ["controller"],
  "platforms": ["windows"]
}
```

即：**只对 Windows 主控端（controller）生效**。因为只在解码器选择层生效：

- 不修改 `GameViewer.exe` / `streamer.dll` 任何字节，不改数字签名
- 不涉及账号登录、会员权益、帧率档位、服务端校验
- 保存前自动备份为 `bin\streamer-config.json.bak-soft`，可随时一键还原

## 使用方法

1. 下载本仓库（Code → Download ZIP，或 `git clone`）
2. 双击 **`scripts\apply.cmd`**，在 UAC 弹窗点「是」
3. 脚本会自动：
   - 自动定位 UU 远程安装目录（注册表 `HKCU\Software\Netease\GameViewer\instDir`、运行中进程路径、常见路径）
   - 检查 `bin\streamer.dll` 是否包含这两个配置键（版本不支持则拒绝执行）
   - 备份原配置 → 停止客户端/服务 → 写入规则 → 重启服务并拉起客户端
4. 重新连接被控端，确认画面不再花屏

**还原**：双击 **`scripts\revert.cmd`**（优先用 `.bak-soft` 备份恢复；没有备份时从 JSON 中移除注入的规则）。

### 命令行参数

```powershell
# 只预览，不写文件
powershell -ExecutionPolicy Bypass -File scripts\apply.ps1 -DryRun

# 手动指定安装目录（自动探测失败时）
powershell -ExecutionPolicy Bypass -File scripts\apply.ps1 -InstallDir "D:\Program Files\Netease\GameViewer"

# 写入配置但不重启客户端/服务
powershell -ExecutionPolicy Bypass -File scripts\apply.ps1 -NoRestart
```

两个脚本都支持 `-InstallDir` / `-DryRun` / `-NoRestart`。

## 实测环境

| 项目 | 环境 |
|---|---|
| 主控端 | Windows 11 x64，Intel Arc 核显 + GameViewer Virtual Display Adapter + 向日葵虚拟显示驱动 |
| UU 远程版本 | **4.46.0.4716**（Windows 主控端内核，真实版本） |
| 被控端 | 旧款 Mac（旧 Mac mini，macOS / Apple Silicon） |
| 结果 | 之前 1080P 下 30fps 花屏、60fps 卡 1fps；改用软解后 1080P 30fps / 60fps 均正常 |

> 其他版本未逐一验证：脚本会先检查 `streamer.dll` 中是否存在这两个键名，不存在就中止，不会写坏配置。建议先用 `-DryRun` 查看日志，或手动把 `bin\streamer-config.json` 复制一份后再试。

## 注意事项 / 免责声明

- 强制软件解码会**增加 CPU 占用**（1080P60 在主流 CPU 上通常可接受）；低端 CPU 可能掉帧
- 只解决**主控端硬解坏帧导致的花屏**；网络丢包、被控端性能不足、分辨率过高导致的卡顿/提示不在解决范围
- 若官方新版本移除了这两个配置键，脚本会因检测不到键名而中止（不会破坏程序）
- 本项目**不是网易官方项目**，与网易公司无关；修改客户端配置文件可能不符合软件许可协议条款，使用前请自行确认并**自担风险**；请遵守所在地法律法规与平台规则
- 仅在自己的设备上使用；请勿用于绕过任何付费权益或破坏服务的行为

## License

[MIT](LICENSE)

---

### English summary

When controlling an **old Mac** (e.g. an older Mac mini) from Windows with UU Remote (NetEase GameViewer), the picture can show corrupted frames if hardware decoding (DXVA) misbehaves on certain GPU / virtual-display setups. `streamer.dll` honors two documented config keys in `bin\streamer-config.json` — `force_software_decoder` and `disable_dxva` — with per-role/platform rules. This repo provides a small PowerShell tool (with UAC wrapper and one-click revert) that adds those rules for `controller` + `windows` only. It touches no binaries, no signatures, no account entitlements. Tested on UU Remote 4.46.0.4716 (Windows controller) connected to an old Mac mini. Run `scripts\apply.cmd` to apply, `scripts\revert.cmd` to restore.
