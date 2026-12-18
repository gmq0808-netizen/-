# Nexora 星枢

自有品牌网络加速客户端，基于开源 Bettbox (GPL-3.0) / Mihomo 内核复刻。
无账号体系：粘贴订阅链接（或扫码/导入配置文件）即可使用。

## 构建（GitHub Actions，推荐）
1. 把本目录推到你的 GitHub 仓库（保留 .github/workflows/build.yaml）。
2. 打 tag：git tag v1.0.0 && git push origin v1.0.0
3. Actions 自动构建 Android (arm64/amd64/arm/universal) 与 Windows (amd64)，
   产物在该次运行的 Artifacts / Release 中下载。

## 本地构建
- Android: flutter pub get && dart setup.dart android --arch arm64 && flutter build apk --release --target-platform android-arm64
- Windows（需 Windows + Visual Studio）: flutter pub get && dart setup.dart windows --arch amd64 && flutter build windows --release

## 品牌配置
- 名称/包名: lib/common/identity.dart (Nexora / com.nexora.app)
- 图标: assets/images/icon.png、android mipmap、windows/runner/resources/app_icon.ico
- 更新源占位: lib/common/constant.dart repository = 'nexora-app/nexora'（换成你的仓库）

## 合规
GPL-3.0：分发时保留 LICENSE 与开源声明，源码需可获取。
