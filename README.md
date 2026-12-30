# Best-effort reconstructed source (from `tftmod.dylib`)

This is a **best-effort, partial reconstruction** based on static evidence extracted from `extracted/tftmod.dylib` (symbols, ObjC selector/class names, `__cfstring`/cstring labels, and disassembly). It is **not** the original source, **not complete**, and **not expected to compile as a drop-in replacement** for the original binary.

## Evidence used
- **Classes (strings/symbols):** `TFTModUI`, `TFTModOverlayController`, `TFTModPassthroughWindow`, `TFTModPassthroughView`, `TFTModMetaFetch`, `TFTModDDragon`, `TFTModPortraits`, `CofiGateViewController` (gate exists in binary).
- **UI methods (disasm/symbol refs):** `buildPanelIn:`, `buildFloatBarIn:`, `buildIconIn:`, `buildAutoView`, `buildManualView`, `buildCompView`, `buildSkinView`, `buildMediaView`, `buildSettingsView`, `layoutFloatBar`, `syncFloatBar`, `togglePanel`, `onTab`, `onModeChanged`, `onFloatToggleAuto`, `onAssist:`, `loadAssist`, `renderManual`, `renderAuto`, `ensureMediaWebView`, `layoutMediaControls`, plus many `onMedia*`/manual/skin/comp handlers.
- **NSUserDefaults keys seen:** `tftmod.assistItems`, `tftmod.assistSell`, `tftmod.assistBoard`, `tftmod.assistLoot`, `tftmod.manualFloor2`, `tftmod.manualStarUp`, `tftmod.manualLevel`, `tftmod.manualGoals`, `tftmod.v3.mediaLastUrl`, `tftmod.auto.targets`, `tftmod.v3.floatCompact`.
- **Assist row (disassembly):** 4 buttons created in order `G,B,X,N` with tags `0..3` mapped to `tftmod.assistItems/Sell/Board/Loot` (`loadAssist`/`onAssist:`). The letters correspond to icon-font glyph slots in the real UI.

## Requested changes applied in this reconstruction
- Removed **Media** tab + media feature/UI/handlers.
- Removed **Auto** tab + auto feature/UI.
- Removed **Settings** tab.
- Kept only **Assist** mode and **Manual** mode.
- Moved Assist settings from Settings into the **Manual** page.

## What is intentionally stubbed / unknown
- Actual game hooking (Substrate/MSHook), memory offsets, vtable/ProcessEvent hooks, TFT internal classes.
- Real automation logic (auto roll/level/pick/board/items/loot/sell), comp solving, DDragon/MetaTFT parsing details.
- Exact original layout/colors/fonts/icon glyphs (many labels are icon-font glyphs in binary).
- Gate/auth/network implementation details (present in binary; only noted here).
- `TFTModOverlayController` wiring / app lifecycle injection points.

## Files
- `TFTModUI_reconstructed.mm` — reconstructed overlay UI/controller skeleton with requested feature removal.