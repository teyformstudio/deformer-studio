<div align="center">
  <img src="assets/AppIcon.png" alt="DeFormer Studio" width="112" />
  <h1>DeFormer Studio</h1>
  <p><strong>Native macOS 12-Stem AI Music Source Separator</strong><br/>Powered by <a href="https://facebookresearch.github.io/DeFormer/">Meta Research DeFormer</a> · Built for Apple Silicon</p>

  <p>
    <a href="https://github.com/teyformstudio/deformer-studio/releases/latest">
      <img src="https://img.shields.io/badge/Download-macOS%20Apple%20Silicon%20(v1.0.1)-06B6D4?style=for-the-badge&logo=apple&logoColor=white" alt="Download macOS" />
    </a>
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-13.0%2B%20arm64-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/Stems-12%20%2B%20Instrumental-06B6D4?style=flat-square" alt="12 Stems" />
    <img src="https://img.shields.io/badge/Engine-PyTorch%20MPS%20fp16-EE4C2C?style=flat-square&logo=pytorch&logoColor=white" alt="PyTorch MPS" />
    <img src="https://img.shields.io/badge/UI-Native%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI" />
    <img src="https://img.shields.io/badge/License-CC--BY--NC--4.0-3B82F6?style=flat-square" alt="License" />
  </p>

  <p>
    <a href="#install--run">Install & Run</a> •
    <a href="#why-deformer-studio">Features</a> •
    <a href="#12-stems">12 Stems</a> •
    <a href="#models--speed">Models & Speed</a> •
    <a href="https://teyform.studio">Teyform Studio</a>
  </p>
</div>

<br/>

<div align="center">
  <img src="assets/screenshot.png" alt="DeFormer Studio macOS App" width="680" />
</div>

<br/>

## Why DeFormer Studio?

Traditional stem separators (Demucs, UVR 4-stem models) stop at `Drums / Bass / Vocals / Other`. **Meta Research DeFormer** breaks that ceiling by separating stereo mixes into **12 distinct instrument families** using latent De-Mix cross-source attention and adversarial fine-tuning.

**DeFormer Studio** wraps DeFormer in a fast, native macOS SwiftUI app optimised specifically for **Apple Silicon (M1 / M2 / M3 / M4)**:

- **Zero-setup standalone macOS app:** Python 3.12, PyTorch, and FFmpeg are bundled inside `DeFormer Studio.app` — no Terminal, Xcode, or Homebrew required.
- **Up to 3× faster on Apple Silicon:** native `float16` weights (`model.half()`) on Metal (`MPS`), CPU STFT/iSTFT (avoiding slow MPS complex fallback), and per-slot decoding that skips unrequested stems.
- **Responsive macOS desktop:** background scheduling (`nice`) and per-block GPU sync keep your cursor, DAW, and macOS UI smooth during separation.
- **Drag & drop anything:** drop `WAV`, `FLAC`, `MP3`, `M4A`, `AIFF`, `MP4`, or `MOV` straight onto the window.
- **Studio-grade export:** `WAV 16-bit`, `WAV 24-bit`, `WAV 32-bit Float`, `FLAC 16-bit`, and `MP3 320 kbps` — automatically organised into `<Output Folder>/<Track Name>/`.
- **Seekable stem preview:** once separation finishes, a compact preview panel expands with Play/Pause, click-and-drag seeking, and Reveal in Finder.
- **100% offline after model download:** models are cached locally in `~/Library/Application Support/DeFormerStudio/models/` with silent background ETag update checks on launch.

---

## Install & Run

### Option 1: Download Standalone App (Recommended)

1. Download **`DeFormer-Studio-v1.0.1-macOS-arm64.zip`** from the [Latest Release](https://github.com/teyformstudio/deformer-studio/releases/latest).
2. Unzip and move **`DeFormer Studio.app`** into `/Applications`.
3. On first launch, **Right-click → Open** (standard macOS Gatekeeper step for unsigned open-source builds).

### Option 2: Build from Source

Requires macOS 13.0+, Xcode Command Line Tools (`swiftc`), Python 3.10+, and `ffmpeg`:

```bash
git clone https://github.com/teyformstudio/deformer-studio.git
cd deformer-studio
chmod +x build.sh
./build.sh
open "DeFormer Studio.app"
```

### One-Time Hugging Face Setup (Free)

Meta distributes the `facebook/DeFormer` weights as a gated repository under **CC-BY-NC 4.0**:

1. Accept the license form at [huggingface.co/facebook/DeFormer](https://huggingface.co/facebook/DeFormer).
2. Generate a free **Read** token at [huggingface.co/settings/tokens](https://huggingface.co/settings/tokens).
3. Click **HF Access** in the top-right corner of **DeFormer Studio** and paste your token.
4. Your token is stored locally in `~/.cache/huggingface/token` — never inside the app bundle. Once downloaded, the app runs completely offline.

---

## 12 Stems

DeFormer Studio can export all 12 instrument stems, a full **Instrumental** mix (everything minus vocals), or fast targeted presets (`Vocals + Instrumental`, `Core Band`, or single-stem extraction):

| # | Stem | Description | # | Stem | Description |
|:-:|:--|:--|:-:|:--|:--|
| 1 | **Vocals** | Lead & backing vocals | 7 | **Keys / Synth** | Organ, synths, electric keys |
| 2 | **Drums** | Full drum kit & percussion | 8 | **Strings** | Orchestral & solo strings |
| 3 | **Bass** | Electric, acoustic & synth bass | 9 | **Wind / Brass** | Horns, sax, woodwinds |
| 4 | **Piano** | Grand & upright piano | 10 | **Pitched Perc** | Marimba, bells, xylophone |
| 5 | **Acoustic Guitar** | Nylon & steel acoustic guitars | 11 | **Sitar** | Plucked ethnic strings |
| 6 | **Electric Guitar** | Clean & distorted electric guitars | 12 | **SFX** | Sound effects & risers |

---

## Models & Speed

| Model | Parameters | Size | Notes |
|:--|:--:|:--:|:--|
| **DeFormer-M** | `152.5M` | ~610 MB | Highest separation quality across all 12 stems (slower — ideal for final renders) |
| **DeFormer-S** | `46.0M` | ~184 MB | ~3× faster processing with strong separation quality (recommended for everyday use) |

> **Tip:** Using **DeFormer-S** with **Overlap `0.25`** or targeted presets (`Vocals + Instrumental`) dramatically reduces separation time on Apple Silicon while preserving clean stem separation.

---

## Credits & License

- **Audio Separation Model:** [Meta Research — DeFormer](https://github.com/facebookresearch/DeFormer) (`CC-BY-NC 4.0`, non-commercial research & personal use).
- **macOS App & Apple Silicon Optimisations:** Built by **[Teyform Studio](https://teyform.studio)**.

<div align="center">
  <br/>
  <sub>If you find DeFormer Studio useful, please consider giving it a ⭐ on GitHub!</sub><br/>
  <sub>© 2027 <a href="https://teyform.studio">Teyform Studio</a></sub>
</div>
