<div align="center">
  <img src="assets/AppIcon.png" alt="DeFormer Studio" width="112" />
  <h1>DeFormer Studio</h1>
  <p><strong>Native macOS 12-Stem AI Music Source Separator</strong><br/>Powered by <a href="https://facebookresearch.github.io/DeFormer/">Meta Research DeFormer</a> · Built for Apple Silicon</p>

  <p>
    <img src="https://img.shields.io/badge/macOS-13.0%2B%20Apple%20Silicon-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/Stems-12%20%2B%20Instrumental-06B6D4?style=flat-square" alt="12 Stems" />
    <img src="https://img.shields.io/badge/Engine-PyTorch%20MPS%20fp16-EE4C2C?style=flat-square&logo=pytorch&logoColor=white" alt="PyTorch MPS" />
    <img src="https://img.shields.io/badge/UI-Native%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI" />
    <img src="https://img.shields.io/badge/License-CC--BY--NC--4.0-3B82F6?style=flat-square" alt="License" />
  </p>

  <p>
    <a href="#quick-start">Quick Start</a> •
    <a href="#why-deformer-studio">Features</a> •
    <a href="#12-stems">12 Stems</a> •
    <a href="#models">Models</a> •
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

- **Up to 2.6–3× faster on Apple Silicon:** native `float16` autocast on Metal (`MPS`), CPU STFT/iSTFT (avoiding slow MPS complex fallback), and per-slot decoding that skips unrequested stems.
- **Responsive macOS desktop:** background process scheduling (`nice`) and short GPU dispatches keep your cursor, DAW, and macOS UI smooth during separation.
- **Drag & drop anything:** drop `WAV`, `FLAC`, `MP3`, `M4A`, `AIFF`, `MP4`, or `MOV` straight onto the window.
- **Studio-grade export:** `WAV 16-bit`, `WAV 24-bit`, `WAV 32-bit Float`, `FLAC 16-bit`, and `MP3 320 kbps` — automatically organised into `<Output Folder>/<Track Name>/`.
- **Built-in stem preview:** as soon as separation finishes, a compact audition panel expands with Play/Pause, live mini-equaliser, and Reveal in Finder.
- **100% offline after model download:** models are cached locally in `~/Library/Application Support/DeFormerStudio/models/` with silent background update checks on launch.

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

## Models

| Model | Parameters | Size | Best For |
|:--|:--:|:--:|:--|
| **DeFormer-M** | `152.5M` | ~610 MB | Maximum separation quality across all 12 stems |
| **DeFormer-S** | `46.0M` | ~184 MB | ~3× faster processing with strong quality |

---

## Requirements

- **macOS 13.0+** (Apple Silicon M1/M2/M3/M4 strongly recommended)
- **Python 3.10+** (`python3`)
- **Xcode Command Line Tools** (`xcode-select --install` for `swiftc`)
- **FFmpeg** (`brew install ffmpeg`) — for MP3/M4A/MP4 input & MP3 export
- Free [Hugging Face](https://huggingface.co) account (for one-time gated model download)

---

## Quick Start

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

## Credits & License

- **Audio Separation Model:** [Meta Research — DeFormer](https://github.com/facebookresearch/DeFormer) (`CC-BY-NC 4.0`, non-commercial research & personal use).
- **macOS App & Apple Silicon Optimisations:** Built by **[Teyform Studio](https://teyform.studio)**.

<div align="center">
  <br/>
  <sub>If you find DeFormer Studio useful, please consider giving it a ⭐ on GitHub!</sub><br/>
  <sub>© 2027 <a href="https://teyform.studio">Teyform Studio</a></sub>
</div>
