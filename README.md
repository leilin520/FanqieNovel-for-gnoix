# 番茄小说（Gnoix 插件）

Gnoix 插件：首页书架，顶栏跟己阅插件版一样（左番茄图标纯展示、
中间书架|书城、右搜索+功能按钮）。书城分小说/短剧/漫画三版块，
各带图册/列表切换；小说版块排行榜/分类发现/猜你喜欢一行、
推荐|小说|经典一行；搜索（只搜小说，含热搜榜）在书架右上搜索
按钮里。书架/书城/阅读背景可自定义图片+罩浓度，小说阅读排版
（字号/行距/段距/边距/背景色/页眉页脚）跟己阅核心项一致。

## 许可证说明

界面形态参考 https://github.com/POf-L/Fanqie-novel-Downloader 。
该仓库无 LICENSE 文件，公开仓库仅含文档/脚本/测试，README 声明
App 源码在另一未公开仓库。本插件全部重写，未使用其任何代码、
图标与素材；名称按使用者要求取「番茄小说」，属二创、非官方版，
与字节跳动/番茄小说无关联。内容版权归原作者与平台所有。

## 接口说明（2026-12-21 无签名实测）

- 小说：fanqienovel.com 公开 Web 接口（推荐/巅峰/分类榜 rank/category
  全参数、出版书单、详情、目录、章节正文 PUA 解码）+ 首页 SSR；
  完结榜无独立接口，用书库完结筛选逐本补明文。锁定章节服务器只
  下发约 200 字试读预览，全文不在客户端。
- 搜索/热搜：novel.snssdk.com 轻量搜索无签名通（genre 0 小说/1 漫画，分页 4 页合并、精确书名排前）；热搜词 search/cue/v 通。
  下载器走 App 签名搜索（search/tab 无签名空体，2026-12-21 实测），
  个别书轻量搜索仍可能搜不到。
- 章节全文：先试 App 全文接口 batch_full/full（下载器同路，无签名
  机房 IP 空体、手机网络可能放行），不行回退官网 SSR（锁定章只有
  约 200 字试读）。下载器能看完是因其带 App 签名。
- 漫画：轻量搜索 genre=1 热门词聚合发现 + 搜索、官网目录、reader
  页 content PUA 反解图片链接。bookmall/tab 实测返回小说推荐
  （tab_type 被忽略），不用。
- 短剧：发现/搜索/剧集/取流全部需 App 签名，无签名接口不存在，
  插件内明确提示，后续考虑接入签名核心（如映果的 lvguo-core）。

## 编译

GitHub Actions 手动触发（Actions → Build fanqie plugin →
Run workflow），产出 Artifacts 里的 fanqie.gnoixplugin.zip（lei 决定不同步到 Release）。
在 Gnoix 插件管理里导入 zip（不要导入文件夹），导入后重启 Gnoix。

## 工作台内更新

manifest 带 `updateURL` 指向本仓库 GitHub Releases API
（`https://api.github.com/repos/leilin520/FanqieNovelDownloader-for-gnoix/releases/latest`）。
CI 目前只出 Artifacts、不发 Release（lei 决定），工作台更新暂
不触发；以后恢复发 Release（tag `v<版本号>`，资产
`fanqie.gnoixplugin.zip`）后，Gnoix 插件工作台按 SemVer 对比
tag 与已装版本，检测到新版显示「可更新」，点更新自动下载、
校验 SHA-256（GitHub 资产 digest）并覆盖安装。升版时同步改
manifest.json 的 version 与 Info.plist 版本号。
