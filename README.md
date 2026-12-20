# 手电筒调试 (FadeTorch)

包名：`com.ntonia.fadetorch`　分类：`工具`　版本：1.3.0

让 iOS 系统手电筒不再“啪”地瞬间亮起/熄灭：可以选择像呼吸一样**缓慢渐亮、缓慢渐暗**，也可以切换成**闪光灯模式**按设定频率闪烁，还可以在**来通知时自动闪烁**提醒。所有模式互不干扰。

- 兼容系统：iOS 15.0 – 17.3.1（iPhone，arm64 / arm64e）
- 越狱形态：**无根（rootless）** 与 **隐根（roothide）** 双版本
- 生效入口：控制中心手电筒、锁屏手电筒按钮、背部轻点、辅助触控等走 SpringBoard 的系统手电筒入口（通过 `SBUIFlashlightController` / `AVFlashlight` 控制的开关都生效）
- 设置即时生效，无需 Respring

## 功能

| 设置项 | 说明 | 默认值 |
| --- | --- | --- |
| 启用缓亮缓灭 | 缓亮缓灭模式开关；关闭后恢复系统原本的瞬间开关 | 开 |
| 闪光灯模式 | 与「启用缓亮缓灭」互斥，开启一个会自动关闭另一个 | 关 |
| 闪光频率 | 1.0–15.0 Hz（0.5 步进），50% 占空比，仅闪光灯模式生效 | 5.0 Hz |
| 渐亮时长 | 从熄灭到最亮（0 → 100% 亮度）的完整用时，0.1–3.0 秒 | 0.8 秒 |
| 渐暗时长 | 从最亮到熄灭（100% → 0 亮度）的完整用时，0.1–3.0 秒 | 0.8 秒 |
| 通知闪烁 | 收到新通知时手电筒按设定频率闪烁，完成后自动熄灭 | 关 |
| 闪烁频率 | 通知闪烁的频率，1.0–15.0 Hz（0.5 步进） | 5.0 Hz |
| 闪烁次数 | 通知闪烁的次数，1–10 次 | 3 次 |
| 仅指定 App | 开启后只有「指定 App」中勾选的应用通知才会触发闪烁 | 关 |
| 指定 App | 从自动生成的应用列表（或手动输入 Bundle ID）中勾选 App | — |

- **缓亮缓灭与闪光灯模式互斥**：两个开关只能开一个；都关闭 = 系统默认的瞬间开关。设置页和引擎都会自动保证不会同时生效。
- **通知闪烁**：手电筒关闭时，收到新通知会按设定频率闪 N 次后自动熄灭；如果手电筒正在使用（缓亮/频闪/常亮），不会打断。新通知通过 SpringBoard 的 `NCNotificationDispatcher` 捕获，重复通知 2 秒内去重。
- **App 白名单**：SpringBoard 启动后会枚举已安装 App 并把列表写入设置；设置页「指定 App」可搜索、勾选或手动添加 Bundle ID。
- 渐变/频闪按**恒定速率**过渡，半途反向切换会从当前实际亮度平滑折返。
- 频率、次数、渐变时长修改后即时生效；频闪进行中拖动频率滑块也会实时改变速度。

## 原理

iOS 的系统手电筒链路（控制中心 / 锁屏按钮 / 背部轻点等）为：

```
SBUIFlashlightController (SpringBoardUI)
  → AVFlashlight (AVFCapture, 私有类)
    → FigFlashlight 服务 → LED
```

本插件以 MobileSubstrate 过滤器注入 `com.apple.springboard`：

1. Hook `-[AVFlashlight setFlashlightLevel:withError:]`：拦截系统一次性设置的 0/1 目标亮度，改为 60Hz 定时器驱动的逐级亮度渐变。淡入完成后停在目标亮度；淡出完成后把亮度置 0。
2. **闪光灯模式**：同一个 Hook 入口在检测到 `strobeEnabled` 时切换到频闪状态机——开启时先把目标亮度设为 ON，之后按 `1 / (2 × 频率)` 秒的间隔在 0 与目标亮度之间切换（50% 占空比）；关闭时停止定时器并把亮度置 0。
3. **通知闪烁**：Hook `-[NCNotificationDispatcher postNotificationWithRequest:]`（UserNotificationsKit），读取通知的 `sectionIdentifier`（即 App Bundle ID）并按白名单过滤，然后通过 `SBUIFlashlightController` 的 `AVFlashlight` 实例执行固定次数的闪烁。
4. Hook `-[SBUIFlashlightController observeValueForKeyPath:ofObject:change:context:]`：渐变/频闪/通知闪烁期间忽略 `flashlightLevel` 的 KVO 回调，避免系统把中间亮度误判成新的档位切换，从而防止控制中心/锁屏开关状态来回跳动。
5. Hook `-[AVFlashlight turnPowerOff]`：如果灯还亮着，先渐暗再真正断电。
6. 如果设备需要，第一次低亮度指令失败时会自动先 `turnPowerOnWithError:` 预热再重试。

两个模式都关闭且通知闪烁关闭时，所有调用直接透传给原实现，行为与未安装插件一致。

## 设置页面

安装后自动出现在「设置」根列表：**设置 → 手电筒调试**。

- 浅蓝渐变背景 + 白色半透明圆角卡片；顶部居中显示插件图标、名称、「版本 1.3.0 · 作者 Ntonia」。
- 卡片依次为：模式卡片（缓亮缓灭 / 闪光灯模式开关 + 闪光频率滑块）、渐变速率卡片（渐亮/渐暗滑块）、通知闪烁卡片（通知闪烁开关、闪烁频率、闪烁次数、仅指定 App 开关、指定 App 入口）、恢复默认设置卡片；底部为说明文字。
- 设置保存在 `com.ntonia.fadetorch` 域，并同步写入 `/var/mobile/Library/Preferences/com.ntonia.fadetorch.plist`；旧版 `com.minis.fadetorch` 的设置会自动迁移读取。
- Sileo 包图标使用仓库根目录的 `icon.png`（control 的 `Icon:` 字段指向其 raw 地址）；设置 App 列表图标位于 `layout/Library/PreferenceLoader/Preferences/FadeTorch.png`（另含 `@2x`/`@3x`，plist 中使用绝对路径，rootless 为 `/var/jb/...`，roothide 重打包时自动去掉 `/var/jb` 前缀）；设置页顶部大图位于 `PrefsResources/FadeTorchHero.png`。

## 安装

从 GitHub Actions 构建产物或 Release 中下载对应版本：

- 无根越狱（Dopamine / palera1n rootless 等）：`FadeTorch-1.3.0-rootless.deb`
- 隐根越狱（roothide 等）：`FadeTorch-1.3.0-roothide.deb`

使用 Sileo / Zebra / Filza 安装后 **Respring** 一次即可生效。

## 构建

仓库自带 GitHub Actions（macos-15）工作流：每次推送都会自动构建 rootless 与 roothide 两个包，并上传 `FadeTorch-debs` artifact；打 `v*` 标签时自动创建 Release。

本地构建（需已安装 Theos、iPhoneOS16.5 SDK）：

```sh
./build.sh
```

输出位于 `dist/`。

## 目录结构

- `FadeTorch.m`：SpringBoard 注入、Hooks、渐变/频闪/通知闪烁引擎（`FTTorchAnimator`）、应用列表生成。
- `FTConfig.h/.m`：设置读写（CFPreferences + plist 双写）。
- `FTPrefs.m`：设置页 `FTPreferencesController` 与 App 选择页 `FTAppPickerController`。
- `FadeTorch.plist`：MobileSubstrate 过滤器（仅注入 `com.apple.springboard`）。
- `PrefsResources/Info.plist`、`PrefsResources/FadeTorchHero.png`：设置 bundle 元数据与顶部大图。
- `icon.png`：Sileo 包图标（512×512）。
- `tools/make_black_icon.py`、`tools/icon_sources/flashlight_black.jpg`：从提供的黑色手电筒素材图生成 Sileo / 设置 / 设置页顶图三个尺寸的图标。
- `tools/apply_icon.sh`：重新生成并应用黑色图标。
- `layout/Library/PreferenceLoader/Preferences/`：设置入口 plist、图标与 `@2x`/`@3x` 图标。
- `roothide-repack.sh`：把 rootless deb 重打包为 roothide deb（改 install_name 为 `.jbroot` 相对路径、重写图标绝对路径并重新签名）。
- `.github/workflows/build.yml`：自动构建。

## 说明

- 本插件针对**系统手电筒**（`AVFlashlight` / `SBUIFlashlightController`）。相机 App 内录像用的 `AVCaptureDevice` 手电筒是另一条 API，不在本插件注入范围内。
- 通知闪烁依赖 SpringBoard 的 `NCNotificationDispatcher`，通知被系统静音/专注模式抑制时可能不会触发；重复通知 2 秒内只闪一次。
- LED 亮度档位由硬件决定，低亮度端的视觉变化可能比高亮度端更细微，属正常现象。
