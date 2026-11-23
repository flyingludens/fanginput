# 设置页 Web 资源（app 自有部分）

本目录只保留 **app 自有**的 Web 源：

- `index.html`：页面骨架
- `fang-app.js`：设置页逻辑（面板、行、下拉、自创输入框、与 Swift 的消息桥）
- `fang-icon.png`：图标

样式库产物（`md-runtime.js`、`fang-runtime.js`、`fang-theme.css`、`fang-layout.css`、`md-styles.css`、`fang-styles.css`）**不在本仓存放**，
由 `mac/build.sh` 在构建时从样式库单一真源 `fang-material-style/dist/` 拉取（环境变量 `FANG_DIST` 可覆盖）。

## 单一真源
样式/运行时真源 = `fang-material-style/dist/`（`node tools/build-web-bundle.mjs` 生成）。改样式去样式库改，app 侧不复制、不手改。

## 许可证
本目录代码为本项目（MIT）的一部分。样式库产物内含 [@material/web](https://github.com/material-components/material-web)（Apache-2.0）等，许可证以各自仓库为准。
