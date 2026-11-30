# KeyPad Ultra (Closed Beta)

將你部 Mac 變成高階藍牙鍵盤＋觸控板，無縫控制 iPad、iPhone、Windows、Android 或另一部 Mac。

## 核心特色

1. **螢幕邊緣自動切換（Edge Switch）**：滑鼠推到指定螢幕邊緣停留 0.18 秒即自動過機；連按兩次 `Esc` 即刻返回 Mac。
2. **觸控板手勢＋平滑 2D 捲動**：支援雙指垂直/水平（AC Pan）慣性捲動、兩指捏合縮放、三指掃動（Home / 多工 / 返回）。
3. **按系統自動切換鍵位（OS Profile）**：`iPadOS` / `iOS` / `Windows` / `Android` / `macOS` 獨立設定，連 Windows/Android 自動將 `Cmd` 換成 `Ctrl`。
4. **智能分段貼上（Smart Paste）**：長文字分批傳送防漏字，含中文／Emoji 時會彈出 HUD 提醒。
5. **浮動 HUD＋快速切換列**：`⌘ + ⌥ + Space` 一眼睇清同切換所有已配對裝置。
6. **休眠喚醒自動重連**：Mac 醒機或斷線後自動嘗試重連。
7. **純選單列現代介面**：原生 macOS SwiftUI Menu Bar Popover，平時隱形唔阻 Dock。

---

## 測試者安裝方法（Closed Test）

1. 去本倉庫右側 **Releases** 下載最新嘅 `KeyPadUltra-v1.0.0-beta.1-macos-arm64.zip` 並解壓。
2. 將 `KeyPadUltra.app` 拖入「應用程式（Applications）」資料夾。
3. **首次打開**：因為係內部測試版（Ad-hoc 簽名），首次雙擊如見警告，請喺終端機執行或到「系統設定 → 隱私權與安全性」按「仍要打開」：
   ```bash
   xattr -cr /Applications/KeyPadUltra.app
   ```
4. 授權 **藍牙（Bluetooth）** 及 **輔助使用（Accessibility）** 權限。
5. 點擊右上角選單列鍵盤圖示 → 按「配對」連接裝置即可試用。

## 常用快捷鍵

| 快捷鍵 | 功能 |
| --- | --- |
| `⌘ + ⌥ + K` | 接管 / 釋放鍵鼠 |
| `Esc` 連按兩次 | 緊急返回 Mac |
| `⌘ + ⌥ + Space` | 打開快速切換裝置面板（HUD） |
| `⌘ + ⇧ + V` | 智能貼上剪貼簿 |

## 自行編譯（macOS 14+ / Apple Silicon）

```bash
swift run KeyPadCoreVerifier
./scripts/build_app.sh
```

## 回報問題（Bug Report）

請喺本倉庫 **Issues** 留低：
- Mac 型號及 macOS 版本
- 目標裝置（例如 iPadOS / Windows / Android 版本）
- 遇到嘅問題同重現步驟
