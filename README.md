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

## 接口说明

- 小说：fanqienovel.com 公开 Web 接口与首页/榜单 SSR 数据
  （排行榜推荐、分类、Top30、详情、目录、章节正文含 PUA 字体
  解码）。锁定章节服务器只下发约 200 字试读预览，全文不在客户端。
- 搜索/热搜：Web 搜索接口有滑块验证、App 接口可能需签名，
  插件多路尝试，失败时明确提示；热搜榜取不到时以热门榜书名兜底。
- 漫画/短剧：App 接口（tab_type 8/11、目录、batch_full 图片、
  multi_video_model 取流）多主机多 aid 尝试，可能被风控拦截，
  失败明确提示，不静默空白。

## 编译

GitHub Actions 手动触发（Actions → Build fanqie plugin →
Run workflow），产出 fanqie.gnoixplugin.zip 并自动发 Release。
在 Gnoix 插件管理里导入 zip（不要导入文件夹），导入后重启 Gnoix。

## 工作台内更新

manifest 带 `updateURL` 指向本仓库 GitHub Releases API
（`https://api.github.com/repos/leilin520/FanqieNovelDownloader-for-gnoix/releases/latest`）。
CI 每次编译自动发 Release（tag `v<版本号>`，资产
`fanqie.gnoixplugin.zip`），Gnoix 插件工作台按 SemVer 对比
tag 与已装版本，检测到新版显示「可更新」，点更新自动下载、
校验 SHA-256（GitHub 资产 digest）并覆盖安装。升版时同步改
manifest.json 的 version 与 Info.plist 版本号。
