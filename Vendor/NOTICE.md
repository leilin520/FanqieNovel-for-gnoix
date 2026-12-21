# 签名核心第三方声明

- lvguo-core（https://github.com/Amor5207/lvguo-core，GPL-3.0）：
  番茄 App 接口签名（x-argus/x-ladon/x-gorgon/x-medusa 等）、匿名
  设备注册、短剧搜索/详情/取流与本地媒体解密服务，静态链接进插件。
  对应源码：CI 编译时从 oilycn/Gnoix-HongGuoPlugin 仓库拉取同一份
  Vendor/lvguo（上游固定提交
  b6a23b0757f5fe77a451a5925133aeba0f00e45a 源码包 + 0001–0005
  补丁），再叠加本仓库 `Vendor/lvguo/0006-fanqie-actions.patch`
  （新增 fanqie.request / fanqie.content 两个动作：通用签名请求、
  registerkey 换密钥 + batch_full 正文 AES 解密），构建脚本
  `Vendor/build-core.sh`。许可证全文见 `Licenses/GPL-3.0.txt`。
- 本插件不内置任何小说/漫画/短剧内容、账号或 Cookie；内容由运行时
  向番茄官方接口请求，权利归原作者与平台。分发包含本插件的构建
  产物时，请同时遵守 GPL-3.0 的源码提供义务。
