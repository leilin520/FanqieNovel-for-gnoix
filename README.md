# 番茄小说（Gnoix 插件）

Gnoix 插件：首页书架，顶栏跟己阅插件版一样（左番茄图标纯展示、
中间书架|书城、右搜索+功能按钮）。书城分小说/短剧/漫画三版块，
各带图册/列表切换；小说版块排行榜/分类发现/猜你喜欢一行、
推荐|小说|经典一行；搜索（只搜小说，含热搜榜）在书架右上搜索
按钮里。书架/书城/阅读背景可自定义图片+罩浓度，小说阅读排版
（字号/行距/段距/边距/背景色/页眉页脚）跟己阅核心项一致。

## 许可证说明

开发灵感来自 https://github.com/POf-L/Fanqie-novel-Downloader 。
该仓库无 LICENSE 文件，公开仓库仅含文档/脚本/测试，README 声明
App 源码在另一未公开仓库。本插件全部重写，未使用其任何代码、
图标与素材；名称按使用者要求取「番茄小说」，属二创、非官方版，
与字节跳动/番茄小说无关联。内容版权归原作者与平台所有。

## 接口说明（2026-12-21 签名版实测）

v1.2.0 起内置 lvguo-core（GPL-3.0，见 Vendor/NOTICE.md）签名
核心，新增 fanqie.request / fanqie.content 两个动作。VM 实测通：
签名搜索（小说 tab_type=1 genre 过滤、漫画 genre=1、短剧
tab_type=11）、bookmall 发现（漫画 tab_type=9 / 短剧 8）、签名
目录（小说/漫画）、registerkey 换密钥 + batch_full 正文 AES 解密
（锁定章全文、漫画 picInfos 图片 JSON）、短剧核心
search/detail/rank/home。短剧 play 取流走核心本地解密服务
（与映果同一核心+补丁，真机为准）。

- 小说榜单/分类/经典仍走 fanqienovel.com 公开 Web 接口；
  经典为出版书单（data.publication_list）。
- 搜索/正文/漫画图片签名路失败时回退无签名路（轻量搜索、SSR
  试读、reader 页 PUA 反解）。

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
