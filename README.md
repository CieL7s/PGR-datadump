# PGR-datadump (EN 7.0.0)

Dataset terstruktur, katalog manifest `matrix`, referensi engine/URP, dan helper extractor lokal untuk **Punishing: Gray Raven EN (Global) 7.0.0** (build `1843709`, Unity `2022.3.52f1c1`).

Digunakan sebagai referensi data pendamping untuk [RielsLaunchers](https://github.com/CieL7s/RielsLaunchers) (`riels-local`).

## Yang ADA di repo ini

| Folder / File | Isi | Ukuran |
|---|---|---|
| `table/` | **1.274** tabel game otoritatif `.tsv` (item, karakter, stage, story, shop, gacha, emoji, portrait, BigWorld, dll.) | ~45.5 MB |
| `lua/` | **12.207** script Lua plain-text EN 7.0.0 dari bundle client (`matrix`: `10.643`, `dlcfight`: `1.500`, `launch`: `64`, `0` bytecode) + `provenance.json` | ~78.8 MB |
| `manifests/summary.json` | Ringkasan `matrixmanifest` (`37ec7ceb97560217`), SHA-1 `index`, dan hitungan per kategori | < 1 KB |
| `manifests/all_assets.tsv.gz` | Seluruh **188.950** path aset logis → nama bundle (dari **89.059** bundle `matrix`) | ~2.1 MB |
| `manifests/wallpapers_bg.tsv` | Login/lobby backgrounds, CG, loading screen, Spine, cutscene, `Scene3DPrefab` (**8.821** entri) | ~0.73 MB |
| `manifests/characters_models.tsv` | Model karakter, coating, senjata, CUB (**39.313** entri) | ~4.2 MB |
| `manifests/ui_textures.tsv` | Atlas UI, ikon item/shop, portrait, frame, emoji (**2.965** entri) | ~0.30 MB |
| `manifests/audio_movies.tsv` | File `.acb`, `.awb`, `.usm`, BGM/voice/video (**5.318** entri) | ~0.32 MB |
| `manifests/tables_and_lua.tsv` | Mapping bundle tabel & Lua (**36.085** entri) | ~3.59 MB |
| `manifests/shaders_materials.tsv` | Shader, compute, material, URP pipeline asset (**14.338** entri) | ~1.69 MB |
| `engine/client_metadata.json` | Metadata EN 7.0.0, hash referensi SHA-256/SHA-1, ukuran instalasi lokal | < 2 KB |
| `engine/boot.config` | `boot.config` asli Unity `2022.3.52f1c1` | < 1 KB |
| `engine/urp_quality_settings.json` | Dump live semua field & enum `RenderPipelineQualityManager` 7.0.0 | ~6 KB |
| `engine/runtime_findings.md` | Catatan teknis runtime 7.0.0 (AA/TAA/FSR/SGSR, 16× AF, `mips=1` shimmer, `XUi` profiler, split `app.info`) | ~4 KB |
| `scripts/pgr_bundles.py` | Utility dekripsi/parse bundle UnityFS terproteksi PGR | ~48 KB |
| `scripts/extract_asset.py` | CLI pencari `all_assets.tsv.gz` & extractor bundle lokal (`TextAsset` / PNG) | ~3 KB |

## Yang sengaja TIDAK di-upload

Repository ini bersifat **public**. Untuk mematuhi batas ukuran GitHub dan menjaga aset berhak cipta / keamanan:
- **Raw bundle `.uab` / `.usm` / `.acb`** (`resource/matrix` = **92,2 GB / 111.853 file**, `document/matrix` = **5,88 GB / 4.454 file**) tidak di-upload.
- **Binary engine** (`GameAssembly.dll`, `UnityPlayer.dll`, `PGR.exe`, `PGRBase.dll`, `KRSDK*.dll`) tidak di-upload.
- **Kredensial, token, konfigurasi lokal/AI** tidak pernah disimpan di sini.

## Cara pakai

### 1. Cari lokasi aset / wallpaper / ikon
```bash
python scripts/extract_asset.py search uilogin
python scripts/extract_asset.py search IconEv63Pay
python scripts/extract_asset.py search R3Chaos
```

### 2. Ekstrak aset dari install PGR lokal
```bash
# Ekstrak TextAsset saja
python scripts/extract_asset.py extract <path-ke-bundle.uab> --out ./out

# Ekstrak TextAsset + gambar PNG (butuh UnityPy, lz4, pycryptodome, Pillow)
python scripts/extract_asset.py extract <path-ke-bundle.uab> --out ./out --images
```

### 3. Struktur EN 7.0.0
- `document/matrix/index` SHA-1: `ea32ecd0c1abf1383d8cb152e277e8d43e5acecd` (`9.618.304` byte)
- `document/matrix/37ec7ceb97560217` (`matrixmanifest`): `4.529.865` byte, **89.059** bundle, **188.950** aset
- Engine: Unity `2022.3.52f1c1`, IL2CPP, D3D11 SM 5.0
