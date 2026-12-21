# 手电筒调试 (FadeTorch)

包名：`com.ntonia.fadetorch`　分类：`工具`　版本：1.7.1

插件介绍：手电筒LED灯调试，多种模式自行测试

让 iOS 系统手电筒不再“啪”地瞬间亮起/熄灭：可以选择像呼吸一样**缓慢渐亮、缓慢渐暗**，也可以切换成**闪光灯模式**按设定频率闪烁，还可以在**来通知时自动闪烁**提醒。

- 兼容系统：iOS 15.0 – 17.3.1（iPhone，arm64 / arm64e）
- 越狱形态：**无根（rootless）** 与 **隐根（roothide）** 双版本
- 生效入口：控制中心手电筒、锁屏手电筒按钮、背部轻点、辅助触控等走 SpringBoard 的系统手电筒入口
- 设置即时生效，无需 Respring

## 设置项（按界面顺序）

**插件开启**（总开关；关闭后所有功能暂停，恢复系统默认表现）

**通知闪烁卡片**
- 通知闪烁（开/关）
- 指定app（开/关；开启后只有「选择app」里勾选的 App 通知才触发）
- 选择app（可搜索、勾选已安装 App，也可手动添加 Bundle ID）
- 闪烁频率：0–15 Hz（0.5 步进，默认 5.0 Hz）
- 闪烁次数：0–10 次（默认 3 次；0 次或 0 Hz 时不闪烁）

**闪光灯模式卡片**
- 闪光灯模式（开/关，与缓亮缓灭模式互斥，开启一个会自动关闭另一个）
- 闪光频率：0–15 Hz（0.5 步进，默认 5.0 Hz；0 Hz 视为常亮不闪）

**缓亮缓灭模式卡片**
- 缓亮缓灭模式（开/关，与闪光灯模式互斥）
- 缓亮时长：0.1–3.0 秒（默认 0.8 秒；0 → 100% 亮度完整用时）
- 缓灭时长：0.1–3.0 秒（默认 0.8 秒；100% → 0 亮度完整用时）

**特殊闪烁卡片**
- 解锁闪烁（开/关）：解锁完成后按设定频率闪烁
- 静音闪烁（开/关）：拨动静音开关时闪烁
- 来电闪烁（开/关）：有来电时闪烁
- 闪烁频率：0–15 Hz（0.5 步进，默认 5.0 Hz）
- 闪烁次数：0–10 次（默认 3 次）

其他说明：
- 所有滑块按档位步进时有轻微震动触感反馈（`UISelectionFeedbackGenerator`）。
- 浅色使用浅蓝渐变、深色使用深色渐变；每个模式单独一张磨砂玻璃卡片，卡片左右留白 30pt；顶部居中图标 + 「版本 1.7.1 · 作者 Ntonia」。
- 已移除「恢复默认设置」按钮和页面底部说明小字；卡片高度与间距已压缩，尽量一页显示全部设置。
- 通知闪烁仅在系统手电筒关闭且没有渐变/频闪进行时触发；手电筒已开启时不会打断。同一通知 2 秒内去重。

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
3. **通知闪烁**：Hook `-[NCNotificationDispatcher postNotificationWithRequest:]`（UserNotificationsKit），读取通知的 `sectionIdentifier`（即 App Bundle ID）并按白名单过滤，然后通过 `SBUIFlashlightController` 的 `AVFlashlight` 实例执行固定次数的闪烁。SpringBoard 启动 2 秒后枚举 `LSApplicationWorkspace` 的 User App + Messages，写入设置里的 `installedApps` 供选择页使用。
4. Hook `-[SBUIFlashlightController observeValueForKeyPath:ofObject:change:context:]`：渐变/频闪/通知闪烁期间忽略 `flashlightLevel` 的 KVO 回调，避免系统把中间亮度误判成新的档位切换，从而防止控制中心/锁屏开关状态来回跳动。
5. Hook `-[AVFlashlight turnPowerOff]`：如果灯还亮着，先渐暗再真正断电。
6. **特殊闪烁**：Hook `-[SBLockScreenManager lockScreenViewControllerDidDismiss]` 触发解锁闪烁；Hook `SBRingerControl` 的 `setRingerMuted:` / `setRingerMuted:withFeedback:reason:clientType:` 等变体（比较 `_ringerMuted` 变化）触发静音闪烁；通过 CallKit 的 `CXCallObserver` 监听非呼出电话出现触发来电闪烁。三者共用同一套 0–15 Hz / 0–10 次闪烁引擎，1 秒内去重。
7. `插件开启` 关闭时所有 Hook 直接透传原实现，不执行渐变、频闪、通知闪烁与特殊闪烁。

## 设置页面与图标

安装后自动出现在「设置」根列表：**设置 → 手电筒调试**。

- 设置保存在 `com.ntonia.fadetorch` 域，并同步写入 `/var/mobile/Library/Preferences/com.ntonia.fadetorch.plist`；旧版 `com.minis.fadetorch` 的设置会自动迁移读取。
- **设置列表图标修复**：PreferenceLoader 的相对 `icon` 文件名需要从偏好设置 bundle 的资源里查找；图标现在放在 `PrefsResources/`（会被打包进 `FadeTorchPrefs.bundle`）：`FadeTorchIcon.png`(29px)、`FadeTorchIcon@2x.png`(58px)、`FadeTorchIcon@3x.png`(87px)；同时在 `layout/Library/PreferenceLoader/Preferences/` 保留一份同名文件作为兜底。plist 中写 `icon = FadeTorchIcon.png`，与已正常显示图标的 GameCard / ScrollshotCC 的写法一致。
- Sileo 包图标使用仓库根目录的 `icon.png`（control 的 `Icon:` 字段指向其 raw 地址）。
- 设置页顶部大图位于 `PrefsResources/FadeTorchHero.png`。

## 安装

从 GitHub Actions 构建产物或 Release 中下载对应版本：

- 无根越狱（Dopamine / palera1n rootless 等）：`FadeTorch-1.7.1-rootless.deb`
- 隐根越狱（roothide 等）：`FadeTorch-1.7.1-roothide.deb`

使用 Sileo / Zebra / Filza 安装后 **Respring** 一次即可生效。若设置列表仍显示旧图标/旧名称，请把「设置」App 从多任务划掉再打开一次。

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
- `PrefsResources/Info.plist`、`FadeTorchHero.png`、`FadeTorchIcon*.png`：设置 bundle 元数据、顶部大图与设置列表图标。
- `icon.png`：Sileo 包图标（512×512）。
- `tools/make_black_icon.py`、`tools/icon_sources/flashlight_black.jpg`：从提供的黑色手电筒素材图生成 Sileo / 设置 / 设置页顶图三个尺寸的图标。
- `tools/apply_icon.sh`：重新生成并应用黑色图标。
- `layout/Library/PreferenceLoader/Preferences/`：设置入口 plist 与图标兜底副本。
- `roothide-repack.sh`：把 rootless deb 重打包为 roothide deb（改 install_name 为 `.jbroot` 相对路径并重新签名）。
- `.github/workflows/build.yml`：自动构建。

## 说明

- 本插件针对**系统手电筒**（`AVFlashlight` / `SBUIFlashlightController`）。相机 App 内录像用的 `AVCaptureDevice` 手电筒是另一条 API，不在本插件注入范围内。
- 通知闪烁依赖 SpringBoard 的 `NCNotificationDispatcher`，通知被系统静音/专注模式抑制时可能不会触发；重复通知 2 秒内只闪一次。
- LED 亮度档位由硬件决定，低亮度端的视觉变化可能比高亮度端更细微，属正常现象。
