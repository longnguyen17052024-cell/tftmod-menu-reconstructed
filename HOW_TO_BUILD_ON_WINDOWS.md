# Get the new `tftmod.dylib` from Windows (GitHub Actions workaround)

Windows cannot compile iOS arm64 Objective-C++ (no Xcode/iOS SDK). This project builds in the cloud via **GitHub Actions** and downloads the resulting `tftmod.dylib` back to Windows.

The workflow (`.github/workflows/build.yml`) runs on `ubuntu-latest` (the account's GitHub-hosted macOS runners are unavailable), fetches a public iPhoneOS 13.3 SDK (headers + `.tbd` stubs), compiles with `clang -target arm64-apple-ios13.0` + `lld`, and ad-hoc signs with `ldid`. Repo used: `https://github.com/longnguyen17052024-cell/tftmod-menu-reconstructed`.

We already prepared the full build project in this folder:
- `TFTModUI_reconstructed.h`
- `TFTModUI_reconstructed.mm` (new menu: Manual/Comp/Skin tabs, Assist+Manual modes, Assist settings inside Manual)
- `TFTModOverlayController_reconstructed.mm` (auto-installs overlay on app launch)
- `.github/workflows/build.yml` (GitHub Actions macOS build + ad-hoc sign + artifact upload)
- `build_mac.sh` (optional local Mac build)

## Option A — GitHub website (no terminal needed)

1. Go to https://github.com → sign in → **New repository** (name anything, e.g. `tftmod-menu-reconstructed`, Public is fine).
2. Upload **all files** from this folder, **including the hidden `.github\workflows\build.yml`**.
   - Tip: in Windows File Explorer enable *View → Show → Hidden items* so you can see `.github`.
   - If the web upload skips the hidden `.github` folder, use Option B (Git commands) instead.
3. Open the repo → **Actions** tab → click **"Build TFTMod Reconstructed Menu Dylib"** → **Run workflow** (or just push triggers it automatically).
4. Wait ~1–3 minutes → open the completed run → under **Artifacts**, download `tftmod-reconstructed-menu` (a `.zip`).
5. Extract `tftmod.dylib` from that zip and put it at:
   `D:\IPA\extracted\tftmod-reconstructed.dylib`
6. Tell me it's there (or I can detect it) and I will replace `Payload/TFTClient-IOS-Shipping.app/Frameworks/tftmod.dylib` in the IPA so you can install it with Feather and see the menu.

## Option B — Git commands from PowerShell (most reliable, keeps `.github`)

```powershell
cd "D:\IPA\extracted\reconstructed_source"
git init
git add .
git commit -m "reconstructed menu source"
git branch -M main
git remote add origin https://github.com/<YOUR_USERNAME>/<YOUR_REPO>.git
git push -u origin main
```

Then: GitHub repo → **Actions** → wait for "Build TFTMod Reconstructed Menu Dylib" → download artifact `tftmod-reconstructed-menu` → unzip `tftmod.dylib` → put in `D:\IPA\extracted\`.

## Option C — I do it end-to-end if you authenticate `gh`

`gh` is installed here but the stored token is expired (`HTTP 401: Bad credentials`). If you run:

```powershell
gh auth login
```

...and sign in with GitHub, tell me and I can create the repo, push, trigger the workflow, and download `tftmod.dylib` automatically into `D:\IPA\extracted\`.

## Important expectations

- The compiled `tftmod.dylib` from this source is a **menu-preview build**: it replaces the original `tftmod.dylib` (same install name `@executable_path/Frameworks/tftmod.dylib`), so there is **no duplicate class conflict** and **no license gate**.
- Game hooks, real auto/assist/skin/comp logic, and MetaTFT/DDragon fetching are **stubs** in this reconstruction. Buttons will show and toggle settings, but they won't drive the game — this is specifically to **see the new menu first**, as requested.
- Feather will re-sign the whole IPA on install (ad-hoc signature inside the dylib is fine).
