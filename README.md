<h1 align="center">
  <img loading="lazy" src="readme-res/banner.png"/>
</h1>
<p align="center">
  <a href="https://github.com/aaronthetechie1/MonsterROM/blob/seventeenQPR2/LICENSE"><img loading="lazy" src="https://img.shields.io/github/license/aaronthetechie1/MonsterROM?style=for-the-badge&logo=github"/></a>
  <a href="https://github.com/aaronthetechie1/MonsterROM/commits/seventeenQPR2"><img loading="lazy" src="https://img.shields.io/github/last-commit/aaronthetechie1/MonsterROM/seventeenQPR2?style=for-the-badge"/></a>
  <a href="https://github.com/aaronthetechie1/MonsterROM/stargazers"><img loading="lazy" src="https://img.shields.io/github/stars/aaronthetechie1/MonsterROM?style=for-the-badge"/></a>
  <a href="https://sourceforge.net/projects/monsterrom/"><img loading="lazy" src="https://img.shields.io/badge/SourceForge-Downloads-FF6600?style=for-the-badge&logo=sourceforge&logoColor=white"/></a>
  <a href="https://t.me/MonsterROM_NEXT"><img loading="lazy" src="https://img.shields.io/badge/Telegram-MonsterROM-26A5E4?style=for-the-badge&logo=telegram&logoColor=white"/></a>
</p>
<p align="center"><b>MonsterROM</b> (<code>seventeenQPR2</code>) is a custom One UI 9.5 (Android 17) firmware for Exynos Galaxy S21 series devices, forked from <a href="https://github.com/salvogiangri/UN1CA">UN1CA</a>.</p>

> [!NOTE]
> MonsterROM is an independent, unofficial fork of [UN1CA](https://github.com/salvogiangri/UN1CA). **[Salvo Giangreco (salvogiangri)](https://github.com/salvogiangri)**, the original author of UN1CA, is **not affiliated with, involved in, or responsible for** this project in any way. Upstream history, copyright notices, and contributor credits are retained in full. Please do not contact the UN1CA author or UN1CA support channels regarding MonsterROM.

# What is MonsterROM?
MonsterROM is a customised firmware built on the UN1CA build system to bring **One UI 9.5 (Android 17 / SDK 37)** to the Exynos 2100 Galaxy S21 lineup.

The build system compiles the required host tools and kernel from source, downloads and extracts firmware components, applies system and device-specific patches, and generates a flashable OTA zip for the target device.

# Supported Devices
| Device | Codename | Model | Status |
| :--- | :---: | :---: | :--- |
| Galaxy S21 5G (Exynos) | `o1s` | `SM-G991B`, `SM-G991N` | Supported |
| Galaxy S21+ 5G (Exynos) | `t2s` | `SM-G996B`, `SM-G996N` | Supported |

- **Source firmware:** Galaxy S26 (`SM-S942B`, One UI 9.5 / Android 17 / SDK 37)
- **Kernel:** [FloppyKernel 5.10 (`monsterrom-oneui95`)](https://github.com/aaronthetechie1/flop_exynos2100_kernel-5.10), built from source during the ROM build

# Building
In addition to the standard UN1CA build dependencies, make sure you have `fsverity`, `protobuf-compiler`, `python3-protobuf`, and the Android `clang-r596125` toolchain installed (detected automatically in `~/clang-r596125` or via `KERNEL_CLANG_DIR`).

```bash
# Release build
source buildenv.sh o1s # or t2s
unica make_rom -z

# Debug build (enables early adbd without RSA auth and verbose logs)
source buildenv.sh --debug t2s
unica make_rom -z
```

# Features
### Core features:
- Based on Galaxy S26 One UI 9.5 (Android 17) firmware
- EROFS system partitions
- FloppyKernel 5.10 with KernelSU Next
- Stock wallpapers, haptics, display, and audio configs tailored for Galaxy S21 / S21+
- Galaxy AI support
  - Audio eraser
  - Browsing assist
  - Call assist
  - Drawing assist
  - Interpreter
  - Note assist
  - Now brief
  - Photo assist
  - Semantic search
  - Transcript assist
  - Writing assist
- High-end animations and native/live blur
- AOD clock transitions
- Adaptive colour tone and adaptive refresh rate
- Extra brightness and outdoor mode
- Picture remaster, object/shadow/reflection eraser, and image clipper
- Multi-user and Samsung DeX
- Camera privacy toggle and Dual Messenger for all apps
- Custom FlipFont support and 4-digit auto PIN confirm
- Debloated: unnecessary system services and preinstalled apps removed
- [BluetoothLibraryPatcher](https://github.com/3arthur6/BluetoothLibraryPatcher) integrated
- [KnoxPatch](https://github.com/salvogiangri/KnoxPatch) integrated
- Extra CSC features enabled (Call recording, Hiya, Network speed in status bar, AltZLife)

### MonsterROM / UN1CA-exclusive features:
- Integrated OTA updates app
- Native/live blur toggle
- One UI Home animations option
- Vulkan renderer toggle
- Hide installed apps ([Hide My Applist](https://github.com/Dr-TSNG/Hide-My-Applist))
- Hide developer options
- Privacy options from OneROM (mask phone number, IMEI, and serial number in About Phone)
- Allow app downgrade toggle
- Allow installing apps with old `targetSdk` toggle
- Allow secure screenshot toggle
- Screenshot/screen recording detection toggle
- Unlimited Google Photos backup storage
- Games FPS unlock toggle

# Licensing
This project is licensed under the terms of the [GNU General Public License v3.0](LICENSE). External dependencies may be distributed under a different licence, such as:
- [android-tools](https://github.com/nmeum/android-tools), licensed under the [Apache License 2.0](https://github.com/nmeum/android-tools/blob/master/LICENSE)
- [apktool](https://github.com/iBotPeaches/Apktool), licensed under the [Apache License 2.0](https://github.com/iBotPeaches/Apktool/blob/master/LICENSE.md)
- [erofs-utils](https://github.com/sekaiacg/erofs-utils/), dual licence ([GPL-2.0](https://github.com/sekaiacg/erofs-utils/blob/dev/LICENSES/GPL-2.0), [Apache-2.0](https://github.com/sekaiacg/erofs-utils/blob/dev/LICENSES/Apache-2.0))
- [img2sdat](https://github.com/xpirt/img2sdat), licensed under the [MIT License](https://github.com/xpirt/img2sdat/blob/master/LICENSE)
- [platform_build](https://android.googlesource.com/platform/build/) (`ext4_utils`, `f2fs_utils`, `signapk`), licensed under the [Apache License 2.0](https://source.android.com/docs/setup/about/licenses)

# Contributors & Credits
- **[Salvo Giangreco (salvogiangri)](https://github.com/salvogiangri)** and the **UN1CA contributors** for creating [UN1CA](https://github.com/salvogiangri/UN1CA) and KnoxPatch
- **[Flopster101](https://github.com/Flopster101)** for FloppyKernel on Exynos 2100
- **[devcore94](https://github.com/devcore94)** and **[aaronthetechie1](https://github.com/aaronthetechie1)** for One UI 9.5 porting and Exynos 2100 bring-up
- **[DaManMikey](https://github.com/DaDevMikey)** for OneROM privacy options
