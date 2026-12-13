<p align="center"><img src="Reader/Assets.xcassets/AppIcon.appiconset/Icon.png" width="90" alt="见山"></p>

# 见山 · Jianshan

一款为 iPhone 和 Android 手机设计的本地阅读器。翻开一本书，左右滑动翻页，轻点中央调出阅读菜单。书架、进度、书签和阅读统计保存在本机，无需注册。

<p align="center">
  <img src="docs/shelf.png" width="31%" alt="首次打开的空书架">
  <img src="docs/empty-stats.png" width="31%" alt="首次打开的阅读统计">
  <img src="docs/sources.png" width="31%" alt="首次打开的书源管理">
</p>

上图为 Android 版在手机尺寸浏览器中的界面预览。

## 开始阅读

- 全新安装后书架、书源、搜索记录、书签和阅读统计均为空。点击右上角的加号导入自己的 TXT 文件即可离线阅读。升级安装会保留本机已有的个人数据。
- 书架左右滑动切换封面，上滑展开全部藏书，列表到顶后下滑收起。长按书封管理书籍。找书与书源管理在书架右上角，底部是书架、统计和奖项。
- 阅读设置分为排版、翻页和显示。支持导入字体、调整字号、行距、段距与字距、隐藏状态栏、两侧轻点均翻下一页，并可选择无动画、平滑、仿真或上下滑动。开启 iPhone 音量键翻页后，系统音量会同步变化，在音量上下限继续按同方向键无法触发翻页。
- 阅读背景仅预置明亮、书纸、雾灰、浅青和夜间五种纯色，可横向滑动选择，也可导入本地图片。JSON 文件需内嵌 Base64 图片数据，例如 `{"image":"data:image/jpeg;base64,…"}`。请将省略号替换为完整的图片编码。
- 在统计页查看每天及每本书的阅读时间。左右滑动近一年的阅读热力图，点选日期查看当天记录。计时会在应用进入后台或长时间无翻页时暂停。
- 奖项支持自定义分组，每组最多十名。可从书架、阅读记录或搜索结果选书，填写颁奖词和理由。前三名按金、银、铜展示。
- 可从相册或文件更换封面。自行导入书源后，也可以单独选用其他版本的封面，正文来源保持不变。
- 书架与进度不会在两个平台之间自动同步。卸载前请自行保留原文件。

## 联网与隐私

**初始书源为零**。未导入书源时，找书只在本地检索。[查看首次打开的书源页](docs/sources.png)

可通过文件或 HTTPS 链接导入个人有权使用的 JSON 书目或兼容规则。使用链接导入会访问该网址。联网搜索会向启用的站点发送搜索词，加载详情、封面或正文时会请求相应地址。应用不执行书源内嵌的 JavaScript。只导入可信数据，并遵守相应网站的使用条款与内容授权。

搜索和换源会按站点并发检索，先显示已返回的结果。相同请求会合并，最近三个关键词的成功结果在内存中复用三分钟。换源可重新检索，切换前会检查目录与正文。旧 HTTP 地址只尝试 HTTPS，握手失败或证书无效时不会降低安全要求。

本仓库不托管书源列表，也不提供在线书目服务。请勿在议题、截图或合并请求中上传私人书架、凭据、第三方书源或无权分发的文本。

## 构建

### iOS

仓库提供源码。使用自己的 Mac 和 Apple 账户（原 Apple ID）即可为个人 iPhone 签名安装，无需向项目作者提供密码、验证码或设备编号。

1. 在 Mac 上安装 Xcode 26 或更新版本及 iOS 平台支持。下载并解压 [main 分支源码](https://github.com/differance-dfhs/Jianshan/archive/refs/heads/main.zip)，打开 `Folio.xcodeproj`。最低系统为 iOS 17。
2. 在 Xcode 的 Settings → Apple Accounts 中登录自己的 Apple 账户。
3. 选择 Folio 项目下的 Folio 目标，在 Signing & Capabilities 中勾选 Automatically manage signing。Team 选择自己的 Personal Team，将 Bundle Identifier 改为自己独有的标识符。
4. 连接并解锁 iPhone，按系统提示信任这台 Mac，在「设置 → 隐私与安全性」中开启开发者模式并按提示重启。回到 Xcode，选择自己的 iPhone，按 ⌘R 编译安装。
5. 如设备提示需要信任开发者，在「设置 → 通用 → VPN 与设备管理」中核对自己的开发者身份后再确认。信任操作不能为未注册的设备补签。

[苹果免费个人团队说明](https://developer.apple.com/help/account/basics/about-your-developer-account)规定，描述文件自签发起有效期为 7 天。到期后使用相同账户、团队和 Bundle Identifier 重新运行安装。保留原应用并备份重要文件，卸载会清除本机数据。

### Android

支持 Android 8.0 及以上，请保持 Android System WebView 更新。界面由本地 HTML、CSS 和 JavaScript 渲染，Java 层处理文件、联网与系统交互。

构建需要 macOS 或 Linux、JDK 17 或更新版本、Android SDK Platform 35、Build Tools 35.0.0、OpenSSL 和 zip。将 `ANDROID_HOME` 指向 SDK 目录。在仓库根目录运行

```sh
bash Android/build.sh
```

输出为 `Android/build/Jianshan.apk`。首次构建会在仓库外的 `~/.android/jianshan-open` 生成本地开发签名。请保管好该目录，勿将密钥或密码提交到版本库。可用 `BUILD_TOOLS` 指定其他兼容版工具目录。

## 检查

- 在仓库根目录运行 `node Tools/check-public.cjs` 检查书目、预置地址和跟踪文件。支持 Node.js 18.17 及以上。
- 运行 `node Tools/check-public.cjs Android/build/Jianshan.apk` 可额外检查 APK 内的资源清单及每个资源与源码是否一致。
- 构建 APK 后，如已安装 Playwright、Chromium 与 unzip，进入 `Android` 运行 `node qa.cjs`。测试从 APK 解包界面和数据，模拟系统接口并阻止外部请求。实际设备上的文件选择及系统交互仍需真机验证。

## 许可

原创代码和自绘图形采用 [MIT 许可](LICENSE)。字库与 SwiftSoup 分别见[内容来源与第三方许可](NOTICE.md)。
