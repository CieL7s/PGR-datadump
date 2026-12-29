# PGR-datadump

Repo ini berisi data hasil ekstrak dari client **Punishing: Gray Raven EN (Global) 7.0.0** (build `1843709`, Unity `2022.3.52f1c1`). Isinya mencakup tabel game, seluruh script Lua plain-text milik client, indeks path aset dari `matrixmanifest`, catatan teknis runtime, serta script bantu untuk mengekstrak aset dari instalasi lokal.

Repo ini bukan game utuh dan bukan server. Repo ini menjadi tempat referensi terpusat agar pengembangan [RielsLaunchers](https://github.com/CieL7s/RielsLaunchers) (`riels-local`) tidak perlu membongkar ulang file bundle lokal setiap kali membutuhkan data.

## Buat apa repo ini dipakai

- Memeriksa alur UI, logika event, modul pertarungan, dan kontrak paket langsung dari file Lua asli client (`lua/`).
- Menelusuri ID item, karakter, stage, story, shop, gacha, emoji, portrait, dan konfigurasi mode lain di tabel `.tsv` (`table/`).
- Mencari lokasi bundle untuk wallpaper, latar login/lobi, model karakter, coating, ikon UI, audio, video, atau shader tanpa memindai folder game puluhan gigabyte (`manifests/`).
- Menyimpan hasil pengamatan engine 7.0.0 seperti field `RenderPipelineQualityManager`, opsi anti-aliasing, masalah mipmap tekstur karakter, API Unity yang tersedia atau ter-strip, dan hasil profil `XUi` (`engine/`).
- Mengekstrak file `.uab` tertentu langsung dari instalasi PGR di PC sendiri menjadi `TextAsset` atau gambar PNG (`scripts/`).

## Isi repository

| Folder atau file | Isi | Ukuran | Kegunaan utama |
| --- | --- | --- | --- |
| `table/` | 1.274 file `.tsv` EN 7.0.0 | 45,5 MB | Sumber data game (item, karakter, stage, shop, gacha, BigWorld, dan lain-lain) |
| `lua/matrix/` | 10.643 file Lua plain-text (`document/matrix/e6b53fac297abd1a.uab`) | 65,06 MB | Logika UI, manager, konfigurasi client, dan handler jaringan sisi client |
| `lua/dlcfight/` | 1.500 file Lua plain-text (`document/matrix/7b91e1ffc5d8b589.uab`) | 13,25 MB | Skrip pertarungan DLC dan Babylonia |
| `lua/launch/` | 64 file Lua plain-text (`document/launch/59507b0cd8f6e42f.uab`) | 0,50 MB | Skrip tahap awal launch dan updater client |
| `lua/provenance.json` | Hash SHA-1, ukuran, dan jumlah file dari ketiga bundle Lua (0 bytecode) | < 1 KB | Memverifikasi sumber ekstrak saat client naik versi |
| `manifests/all_assets.tsv.gz` | 188.950 path aset logis ke nama bundle dari 89.059 bundle `matrix` | 2,11 MB | Pencarian cepat aset apa pun lewat script |
| `manifests/wallpapers_bg.tsv` | 8.821 entri latar login/lobi, CG, loading screen, Spine, cutscene, dan `Scene3DPrefab` | 0,73 MB | Mencari wallpaper dan latar 3D |
| `manifests/characters_models.tsv` | 39.313 entri model karakter, coating, senjata, dan CUB | 4,20 MB | Mencari prefab dan tekstur karakter |
| `manifests/ui_textures.tsv` | 2.965 entri atlas UI, ikon, portrait, frame, dan emoji | 0,30 MB | Mencari aset tekstur UI dan ikon toko |
| `manifests/audio_movies.tsv` | 5.318 entri `.acb`, `.awb`, `.usm`, BGM, voice, dan video | 0,32 MB | Mencari file suara dan cutscene |
| `manifests/tables_and_lua.tsv` | 36.085 entri pemetaan bundle tabel dan Lua | 3,59 MB | Melacak lokasi bundle script dan tabel |
| `manifests/shaders_materials.tsv` | 14.338 entri shader, compute, material, dan URP asset | 1,69 MB | Referensi riset grafis dan rendering |
| `manifests/summary.json` | Ringkasan `matrixmanifest`, SHA-1 `index`, dan total per kategori | < 1 KB | Ringkasan cepat versi dump |
| `manifests/document_files.tsv.gz` | Daftar file dari tabel `document/matrix/index` | 7,21 MB | Referensi verifikasi patch `document` |
| `engine/client_metadata.json` | Metadata EN 7.0.0, hash referensi SHA-256/SHA-1, dan ukuran lokal | 1,1 KB | Mencocokkan versi client dan integritas hash |
| `engine/boot.config` | File `boot.config` bawaan Unity `2022.3.52f1c1` | < 1 KB | Referensi opsi startup engine |
| `engine/urp_quality_settings.json` | Dump live seluruh field dan enum `RenderPipelineQualityManager` | 6,1 KB | Referensi override grafis `lucia.dll` |
| `engine/runtime_findings.md` | Catatan teknis runtime 7.0.0 | 3,4 KB | Pegangan masalah AA/TAA/FSR/SGSR, 16x AF, mipmap karakter, stutter `XUi`, dan path mod `app.info` |
| `scripts/pgr_bundles.py` | Utilitas dekripsi dan pembacaan bundle UnityFS PGR | 51,6 KB | Dipakai saat membaca atau membedah file `.uab` |
| `scripts/extract_asset.py` | CLI pencari indeks dan extractor bundle lokal | 2,6 KB | Mencari aset di `manifests/` dan mengekstrak `.uab` lokal |

## Yang tidak disimpan di repo ini

Repo ini bersifat publik. File berikut sengaja tidak diunggah karena batas ukuran GitHub, hak cipta aset mentah, atau keamanan:

- Bundle mentah `.uab`, `.usm`, dan `.acb` (`resource/matrix` sekitar 92,2 GB / 111.853 file dan `document/matrix` sekitar 5,88 GB / 4.454 file).
- Binary engine dan library client (`GameAssembly.dll`, `UnityPlayer.dll`, `PGR.exe`, `PGRBase.dll`, `KRSDK*.dll`).
- Token, kredensial, dan konfigurasi lokal atau AI.

Kalau butuh file gambar, model, audio, atau video aslinya, cari nama bundle-nya lewat `manifests/` lalu ekstrak dari instalasi PGR di PC sendiri.

## Cara pakai singkat

### Mencari aset di indeks

```bash
python scripts/extract_asset.py search uilogin
python scripts/extract_asset.py search IconEv63Pay
python scripts/extract_asset.py search R3Chaos
```

### Mengekstrak bundle dari instalasi lokal

```bash
# Hanya TextAsset
python scripts/extract_asset.py extract <path-ke-bundle.uab> --out ./out

# TextAsset beserta gambar PNG (memerlukan UnityPy, lz4, pycryptodome, dan Pillow)
python scripts/extract_asset.py extract <path-ke-bundle.uab> --out ./out --images
```

## Identitas versi dump

- Client: Punishing: Gray Raven EN (Global) 7.0.0, build `1843709`
- Engine: Unity `2022.3.52f1c1`, IL2CPP, D3D11 SM 5.0
- `document/matrix/index` SHA-1: `ea32ecd0c1abf1383d8cb152e277e8d43e5acecd` (9.618.304 byte)
- `document/matrix/37ec7ceb97560217` (`matrixmanifest`): 4.529.865 byte, 89.059 bundle, 188.950 aset
