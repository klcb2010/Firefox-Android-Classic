# Firefox-Android-Classic

<img width="691" height="1500" alt="205810koym2m9k9vxmyc92" src="https://github.com/user-attachments/assets/519ee416-1ab6-4a24-bfd0-f14a7a9d70aa" />
<img width="691" height="1500" alt="205807qer16zr6eeg1x61w" src="https://github.com/user-attachments/assets/4e852ee8-d07f-4a05-a7c7-ef2e3de47d07" />


拿 Firefox 161 的源码，把界面回移成 Firefox 148 的经典 Android 外观。

引擎不降级：GeckoView、浏览器状态层与中间件、ARM64 原生库、私密标签锁与安全逻辑全部保留上游，只重建界面层（工具栏、菜单、主页、标签页）。

---

## 成品

| 项 | 值 |
|---|---|
| 命名 | `Firefox-Android-Classic-<主版本>.<构建号>.apk`，如 `161.114` |
| 包名 | `org.mozilla.firefox`（官方包名） |
| ABI | `arm64-v8a` |<img width="691" height="1500" alt="205807qer16zr6eeg1x61w" src="https://github.com/user-attachments/assets/9287b842-6bea-4423-a7b6-a62ae88b3082" />

| 体积 | 约 129 MB（含 99 种语言的 `omni.ja`） |
| 分发 | GitHub Releases |

与官方版签名不同，**首次安装需先卸载官方版**；之后本仓库各版本可覆盖升级。

---

## 实现的改动

**界面**

- 地址栏、工具栏按钮、导航栏、主页头部、标签列表条目回到 148 的形态
- 菜单从 2x2 宫格恢复为纵向列表：窄卡片、贴右、贴顶展开、直角、统一背景 + 细分隔线、去掉顶部拖拽横条
- 菜单删除翻译页面、反馈网站问题、在应用中打开、添加到主屏幕、打印、另存为 PDF、保存到收藏集；恢复「退出 Firefox」
- 标签页菜单只保留「关闭所有标签页」，入口移到顶部三点菜单

**主页**

- 去掉 Logo、wordmark、隐私按钮、故事按钮、「快捷方式 / 显示全部」标题行
- 快捷方式上限 12 个、默认展开、去钉子图标、整体下移避开壁纸亮区
- 壁纸源硬编码为 Mozilla 官方壁纸地址

**工具栏**

- 去掉「搜索或输入网址」占位文字、阅读模式图标、安全图标蓝点
- 地址栏右侧第一个按钮固定为主页
- 导航按钮行固定 64dp、间距 6dp、靠左紧凑；不显示底部导航栏
- ETP 面板未拦截跟踪器时不渲染状态胶囊；标签页概览去掉「您已受保护」卡片

**标签页管理**

- 顶栏去掉「私密标签页」入口，剩下普通标签 / 标签组 / 同步标签三个自动等分

**外观与兼容**

- 启动图标换成紫色渐变，release 用 Nightly 紫狐狸 + 透明背景
- 中文界面：APK 打包后注入官方 multi-locale `omni.ja`，扩展菜单不再显示英文
- 小米/红米：忽略 MIUI 自身触发的 StrictMode `DiskReadViolation`，避免启动崩溃

细节、调参记录与维护方式见 [mod/modnote.md](mod/modnote.md)。

---

## 构建

GitHub Actions 自动构建。改了 `mod/148/` 下的脚本或 workflow 就会触发，也可手动 dispatch 指定上游版本。

流程：拉 Mozilla 源码 → 注入 `mod/148` → 构建 GeckoView 与 Fenix → 校验 ARM64 库 → 注入多语言 `omni.ja` → 对齐并签名 → 发布 Release → 推送微信通知。

跟进新上游版本的方法见 [UPSTREAM.md](UPSTREAM.md)。

---

## 开源与使用限制

**许可证**

- Mozilla 源码遵循 [MPL 3.0](https://www.mozilla.org/MPL/3.0/)。本仓库只包含注入脚本与构建配置，Mozilla 源码在构建时从官方仓库拉取，不进入本仓库。
- 本仓库自有的脚本与文档同样以 MPL 3.0 提供。

**与 Mozilla 的关系**

- 这是个人项目，**与 Mozilla 没有任何隶属、授权或背书关系**。
- Firefox 名称、Logo 与相关图形是 Mozilla 的商标，本项目仅在描述性意义上使用，不代表官方版本。
- 本项目不修改、不绕过 Mozilla 的任何付费或授权机制。

**分发与使用**

- 构建产物使用自签名证书，与 Mozilla 官方签名不同，两者不能共存于同一设备。
- 仅供个人学习、研究与自用。**禁止商业使用，禁止用于任何形式的有偿分发或上架应用商店。**
- 二次分发时请保留本声明，并自行承担签名与合规责任。

**免责**

- 按「现状」提供，不附带任何明示或暗示的担保。使用本项目的产物所导致的任何数据丢失、账号风险或设备问题，由使用者自行承担。
- 界面回退不等于安全回退：构建会保持上游的引擎与安全逻辑，但产物附带的差异清单（`classic-ui-security-delta.txt`）只是路径级对比，**不构成安全审计**。
- 如 Mozilla 或相关权利人提出要求，本项目将随时停止分发。

---

## 声明

本项目不提供任何破解、去广告订阅、绕过付费墙或破坏 DRM 的能力，也不收集任何用户数据。所有改动都限于 Android 客户端的界面呈现与构建配置。
