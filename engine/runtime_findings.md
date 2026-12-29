# PGR EN 7.0.0 Engine & Runtime Findings

Measured live on `Punishing: Gray Raven` EN 7.0.0 (build `1843709`, Unity `2022.3.52f1c1`, IL2CPP, D3D11 SM 5.0).

## Render Pipeline & Anti-Aliasing
- **Manager class rename:** In 7.0.0 Kuro fixed the legacy typo `RenderPIplineQualityManger` → `UnityEngine.Rendering.Universal.RenderPipelineQualityManager` (assembly `Haru.RenderPIpeline.Runtime.dll`).
- **Built-in upscalers:** `RenderScaleSetting.UpscaleMethod` exposes `None (0)`, `FSR (1)`, and `SGSR (2)` + `FsrShapness`.
- **Default AA:** Stock PC `ForwardAAMethod = 1 (FXAA)` and `DeferredAAMethod = 2/3`. Setting `ForwardAAMethod = 3 (TAA)` with `TemporalAACatmullRom = 0` and `SharpenStrength = 0` avoids fractional ringing.
- **Character texture shimmering root cause:** Lobby/character 2K textures (`_MainTex`, `_BumpMap`, `_MaskTex`, `_PBRMask`, `_DetailMap` on e.g. `R3ChaosMd019011`, `R7LuxiyaMd019371`) ship with **`mipmapCount = 1`**, `filterMode = Bilinear`, `anisoLevel = 1`. Because they lack mipmaps, standard trilinear/anisotropic filtering cannot calm sub-pixel fabric/hair shimmering.
- **SSAO hazard:** `SSAOSetting.Downsample` is an integer divisor (`width / Downsample`); setting `0` crashes the renderer.

## Stripped vs Available Unity APIs
- `QualitySettings.anisotropicFiltering` is stripped in EN 7.0.0.
- `UnityEngine.Texture.get_anisotropicFiltering` / `set_anisotropicFiltering(UnityEngine.AnisotropicFiltering)` and `UnityEngine.Texture.SetGlobalAnisotropicFilteringLimits(int, int)` **are present and work live** (`(16, 16)` forces 16x AF; `(-1, -1)` restores default).
- `Application.backgroundLoadingPriority` is present (stock: `BelowNormal`, can be raised to `High`).
- `QualitySettings.asyncUpload*` setters are stripped; `streamingMipmapsActive` getter reports `false` (`128 MB` budget).
- `QualitySettings.vSyncCount` and `Application.targetFrameRate` work live.

## UI Open/Close Stutter Profile
- Raw `Object.Instantiate` (629 nodes) took `28.6 ms` and `DestroyImmediate` took `3.3 ms`.
- `XLuaUiManager.Open("UiNewFuben")` took `370–462 ms` (`OnStart ~170 ms`) and `Close("UiNewFuben")` took `263–422 ms` (`OnDisable 0.0 ms`, `OnDestroy 0.0 ms`, `UiMain.OnEnable 5 ms`).
- `XUiManager.UiRegisterDict["UiNewFuben"].Recycle = true` and `XResourceManager.EnableSubAssetUnload = false` did not remove the `Close` stall.
- Native microsecond hooks on `XUi` lifecycle methods (`DestroyInternal`, `UnloadUIInternal`, `ReleaseLocalization`, `DestroyUiSprites`, `DestroyUiBackground`, `DestroyIUIComp`, `UnLoadUiModelAndScene`, `DisableInternal`, `ReleaseOnly`, `EnableInternal`, `OnInitInternalStartAsync`, `OnInitInternalEndAsync`) and `XResourceManager.{Unload,ForceUnload,AutoUnload}` all hook cleanly (15/15) on 7.0.0.
- Lua 5.3 full `collectgarbage("collect")` measured `582.9 ms` (`182.2 → 137.9 MB`).

## Mod Loader / `app.info` Split
- When a separate install sets `PGR_Data/app.info` to `kurogame` / `PGR-AscNet`, the launcher writes mods into `%USERPROFILE%\AppData\LocalLow\kurogame\PGR-AscNet\Lua\Matrix\`.
- Unity's `Application.persistentDataPath` still reads `productName = PGR` from `globalgamemanagers`, so stock `XLuaEngine` searches `LocalLow\kurogame\PGR\Lua\Matrix\` instead.

## `XUiPcManager`
- Global Lua exposes `XDataCenter.UiPcManager.IsPc()` and `GetUiPcMode()`.
- Native class `CS.XUiPc.XUiPcManager` exists, though `IsPc()` is not exposed directly on the XLua static table.
