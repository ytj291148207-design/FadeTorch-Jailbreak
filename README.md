# 柔光手电筒 (FadeTorch)

包名：`com.ntonia.fadetorch`　分类：`工具`

让 iOS 系统手电筒不再“啪”地瞬间亮起/熄灭，而是像呼吸一样**缓慢渐亮、缓慢渐暗**；渐亮与渐暗速度可在系统设置中分别调节。

- 兼容系统：iOS 15.0 – 17.3.1（iPhone，arm64 / arm64e）
- 越狱形态：**无根（rootless）** 与 **隐根（roothide）** 双版本
- 生效入口：控制中心手电筒、锁屏手电筒按钮、背部轻点、辅助触控等走 SpringBoard 的系统手电筒入口（通过 `SBUIFlashlightController` / `AVFlashlight` 控制的开关都生效）
- 设置即时生效，无需 Respring

## 功能

| 设置项 | 说明 | 默认值 |
| --- | --- | --- |
| 启用缓亮缓灭 | 总开关；关闭后恢复系统原本的瞬间开关 | 开 |
| 渐亮时长 | 从熄灭到最亮（0 → 100% 亮度）的完整用时，0.1–3.0 秒 | 0.8 秒 |
| 渐暗时长 | 从最亮到熄灭（100% → 0 亮度）的完整用时，0.1–3.0 秒 | 0.8 秒 |

- 渐亮/渐暗按**恒定速率**过渡：例如渐亮设为 1.0 秒时，从 50% 亮度到 100% 亮度用时 0.5 秒。
- 半途反向切换时会从当前实际亮度平滑折返，不会闪断：渐亮途中关灯会立刻从当前亮度渐暗，渐暗途中开灯会从当前亮度渐亮。
- 在控制中心长按手电筒拖动亮度条时，亮度变化同样平滑过渡。
- 支持热更新：在设置里拖动滑块后，下一次开关手电筒立即按新速率执行。

## 原理

iOS 的系统手电筒链路（控制中心 / 锁屏按钮 / 背部轻点等）为：

```
SBUIFlashlightController (SpringBoardUI)
  → AVFlashlight (AVFCapture, 私有类)
    → FigFlashlight 服务 → LED
```

本插件以 MobileSubstrate 过滤器注入 `com.apple.springboard`：

1. Hook `-[AVFlashlight setFlashlightLevel:withError:]`：拦截系统一次性设置的 0/1 目标亮度，改为 60Hz 定时器驱动的逐级亮度渐变。淡入完成后停在目标亮度；淡出完成后把亮度置 0。
2. Hook `-[AVFlashlight turnPowerOff]`：如果灯还亮着，先渐暗再真正断电；如果渐暗已经进行中，等渐暗结束再断电。
3. Hook `-[SBUIFlashlightController observeValueForKeyPath:ofObject:change:context:]`：渐变期间忽略 `flashlightLevel` 的 KVO 回调，避免系统把渐变的中间亮度误判成一次新的档位切换，从而防止控制中心/锁屏开关状态来回跳动。
4. 如果设备需要，第一次低亮度指令失败时会自动先 `turnPowerOnWithError:` 预热再重试。

关闭总开关时，所有调用直接透传给原实现，行为与未安装插件一致。

## 设置页面

安装后自动出现在「设置」根列表：**设置 → 柔光手电筒**。

- 卡片式界面：顶部居中显示插件图标、名称、「作者：Ntonia　版本：1.1.0」，下方依次为总开关卡片、渐变速率卡片（渐亮/渐暗滑块）、恢复默认卡片。
- 设置保存在 `com.ntonia.fadetorch` 域，并同步写入 `/var/mobile/Library/Preferences/com.ntonia.fadetorch.plist`；旧版 `com.minis.fadetorch` 的设置会自动迁移读取。SpringBoard 每次开关手电筒时都会重新读取，因此修改后不需要 Respring。
- Sileo 包图标使用仓库根目录的 `icon.png`（control 的 `Icon:` 字段指向其 raw 地址）；设置 App 列表图标位于 `layout/Library/PreferenceLoader/Preferences/FadeTorch.png`；设置页顶部大图位于 `PrefsResources/FadeTorchHero.png`。

## 安装

从 GitHub Actions 构建产物中下载对应版本：

- 无根越狱（Dopamine / palera1n rootless 等）：`FadeTorch-1.1.0-rootless.deb`
- 隐根越狱（roothide 等）：`FadeTorch-1.1.0-roothide.deb`

使用 Sileo / Zebra / Filza 安装后 **Respring** 一次即可生效。

## 构建

仓库自带 GitHub Actions（macos-15）工作流：每次推送都会自动构建 rootless 与 roothide 两个包，并上传 `FadeTorch-debs` artifact；打 `v*` 标签时自动创建 Release。

本地构建（需已安装 Theos、iPhoneOS16.5 SDK）：

```sh
./build.sh
```

输出位于 `dist/`。

## 目录结构

- `FadeTorch.m`：SpringBoard 注入、Hooks 与渐变引擎（`FTTorchAnimator`）。
- `FTConfig.h/.m`：设置读写（CFPreferences + plist 双写）。
- `FTPrefs.m`：设置页 `FTPreferencesController`。
- `FadeTorch.plist`：MobileSubstrate 过滤器（仅注入 `com.apple.springboard`）。
- `PrefsResources/Info.plist`、`PrefsResources/FadeTorchHero.png`：设置 bundle 元数据与顶部大图。
- `icon.png`：Sileo 包图标（512×512）。
- `tools/make_icons.py`、`tools/apply_icon.sh`：多配色图标生成器与一键切换脚本（`./tools/apply_icon.sh B`）。
- `layout/Library/PreferenceLoader/Preferences/`：设置入口 plist 与图标。
- `roothide-repack.sh`：把 rootless deb 重打包为 roothide deb（改 install_name 为 `.jbroot` 相对路径并重新签名）。
- `.github/workflows/build.yml`：自动构建。

## 说明

- 本插件针对**系统手电筒**（`AVFlashlight` / `SBUIFlashlightController`）。相机 App 内录像用的 `AVCaptureDevice` 手电筒是另一条 API，不在本插件注入范围内。
- LED 亮度档位由硬件决定，低亮度端的视觉变化可能比高亮度端更细微，属正常现象。
