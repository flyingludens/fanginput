# 设置页 Web 资源（已并入本仓）

这些是设置窗口（WKWebView）加载的资源，由本仓 `mac/build.sh` 拷进
`BestInput.app/Contents/Resources/web/`：

- `index.html`：页面骨架（加载 `m3.css` / `fang-m3.js` / `app.js`）
- `m3.css`：页面布局与自创组件样式（`fd-*` 类，手维护）
- `app.js`：设置页逻辑（面板、行、下拉、自创输入框 `fd-input`、与 Swift 的消息桥）
- `fang-m3.js`：官方 `@material/web` 组件注册 + M3 主题/令牌注入（构建产物，压缩版）

## 来源与重新生成

`app.js` / `m3.css` / `index.html` 是手维护源码，直接在本目录改即可。
`fang-m3.js` 由样式库 **fang-material-style** 的 `tools/build-web-bundle.mjs` 打包生成
（官方 `md-*` 组件 + M3 令牌）。若要更新 `fang-m3.js`：

```bash
# 在 fang-material-style 仓里：
node tools/build-web-bundle.mjs
cp dist/fang-m3.js <本仓>/mac/web/fang-m3.js
```

## 许可证

本目录代码为本项目（MIT）的一部分，随本仓 MIT 发布。`fang-m3.js` 内含
[@material/web](https://github.com/material-components/material-web)（Apache-2.0）
等第三方组件，其许可证以各自仓库为准。
