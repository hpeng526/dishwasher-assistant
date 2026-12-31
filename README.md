# 洗碗机助手

用于松下 NP-UW5BH6D 的非官方 Flutter 工具。通过手机拍摄或选择一段面板视频，在设备上判断程序、灯光变化、专用盐提醒及常见异常。无需登录，不向服务器传输视频。系统相机、相册和文件选择器可能保留本地文件或缓存。

## 使用

1. 正对操作面板，从左侧专用盐灯拍到右侧程序键。固定手机，关闭闪光灯，连续拍 5–10 秒。
2. 选择「拍摄面板视频」或「从相册选择」。至少需要 1 秒，最多分析前 10 秒。
3. 滑动进度条核对灯框和跳过的帧。如果偏移，点「重新定位」，可旋转画面，依次点预约时钟和程序九点图标的中心。点灯名可手动修正常亮、闪烁和未亮。

支持水平、侧转和倒置的画面。应用会在三个时刻比对按键布局和灯光颜色，降低录屏字幕、按钮对定位的干扰，再跟踪同一段镜头内的面板。连续两帧跟踪失败时停止向该方向取样，避免混合不同镜头。分析至少需要 10 个有效采样帧。字幕遮住按键、切镜频繁或拍摄角度过斜时，建议重新拍摄。手动定位后如果无法跟踪，界面会提示使用固定灯位。

多盏程序灯同时闪烁时，只有完整匹配且确认同步才显示疑似故障。若有额外灯闪烁，会列出未收录组合和可参考的部分匹配。无法区分程序或烘干设置时，会列出有冲突的指示灯及其状态。

按说明书第 5、10–14、18–19、22 页解释灯光。模式灯闪烁表示对应功能运行中。智洗期间 ECONAVI 闪烁表示正在判断是否进入节能模式。常亮的烘干时长是设置值，程序灯常亮时需结合其他指示灯判断是否已启动。应用会提示与试运行或设置界面相符的灯光组合。画面反光、手抖、遮挡、过短视频和不支持的编码可能导致误判。报警提示须核对声音、排除历史回显和开机自检。进水无法停止时请关闭进水总阀，不要拔电源插头，联系松下客服。

## 构建与下载

[GitHub Actions](../../actions/workflows/mobile.yml) 在推送版本标签（如 `v1.0.0`）时执行检查与测试，再分别在 Linux 和 macOS 上构建。两个平台均成功后发布到 [GitHub Releases](https://github.com/hpeng526/dishwasher-assistant/releases)。普通分支可手动运行，仅上传构建产物。登录 GitHub 后，在成功的运行页下方找到 Artifacts。

- **dishwasher-android-release** 包含正式签名的 APK，适用于 ARM64 Android 8.1 以上。从 v1.0.2 或更早的临时签名测试版迁移，请先备份必要数据并卸载旧版。卸载会清除应用本地数据。此后同签名的新版本可直接覆盖安装。
- **dishwasher-ios-unsigned-ipa** 包含未签名的 `dishwasher-unsigned.ipa`，内部为 `Payload/Runner.app`。先解压 Actions 下载的外层 ZIP，再根据设备和开发团队配置签名。不要直接安装未签名 IPA。
- **dishwasher-ios-unsigned** 包含未签名的 Runner.app，面向 iOS 13 以上，不能直接安装到 iPhone。真机调试需要在 Mac 上打开 ios/Runner.xcworkspace，选择开发团队和可用的 Bundle ID，在 Xcode 中运行。商店或 TestFlight 发布需要相应的 Apple 开发者资质和签名配置。

开发环境使用 Flutter 3.29.3、Dart 3.7、Android SDK 35 和 JDK 17。iOS 需要 macOS、Xcode 和 CocoaPods。

```sh
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --release --target-platform android-arm64  # 未签名
# 在 macOS 上
flutter build ios --release --no-codesign
```

## Android 发布签名

将本项目的密钥库和凭据配置为四个 GitHub Actions 仓库 Secrets，请加密备份原始密钥及密码。不要将密钥或配置值提交到 Git。

- `ANDROID_KEYSTORE_BASE64` 为 JKS 文件的 Base64 内容。
- `ANDROID_KEYSTORE_PASSWORD` 为密钥库密码。
- `ANDROID_KEY_ALIAS` 和 `ANDROID_KEY_PASSWORD` 为密钥别名和密码。

仅签名步骤读取这些值。在 Linux 上设置上述变量和 `ANDROID_HOME` 后也可运行 `bash tool/sign_android.sh`。脚本对齐 APK、签名并验签，仅在成功后输出 `build/signed/app-release.apk`。缺少配置或验签失败会阻止发布。开发调试仍可直接使用 `flutter run`。

## 工作原理

原生 MediaMetadataRetriever 和 AVAssetImageGenerator 按时间取样并处理旋转。Dart 用三个印刷按键的边缘分布估计灯位，再比较每个区域的相对亮度和饱和度，检查多帧变化与多灯同步性。界面和规则位于 lib，平台解码位于 MainActivity.kt 和 AppDelegate.swift。测试使用合成信号，仓库不含个人视频、原始说明书或签名私钥。


## iOS 订阅

稳定版发布后可在兼容的 AltStore / LiveContainer 客户端添加以下源。首次发布前此地址尚不可用。

```text
https://github.com/hpeng526/dishwasher-assistant/releases/latest/download/apps.json
```

源信息从实际 IPA 的 Info.plist 读取。客户端需满足对应的系统版本、签名和设备要求。
