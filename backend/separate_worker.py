#!/usr/bin/env python3
"""DeFormer Studio backend worker: model management and high-quality 12-stem separation."""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Dict, List, Optional

# Ensure Apple Silicon MPS fallback for ops not natively implemented on MPS
os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")

SCRIPT_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent
for candidate_repo in (
    SCRIPT_DIR,
    PROJECT_ROOT / "DeFormer-repo",
    Path.home() / "Library" / "Application Support" / "DeFormerStudio" / "DeFormer-repo",
):
    if (candidate_repo / "deformer").is_dir() and str(candidate_repo) not in sys.path:
        sys.path.insert(0, str(candidate_repo))
MODELS_DIR = Path.home() / "Library" / "Application Support" / "DeFormerStudio" / "models"
MODELS_DIR.mkdir(parents=True, exist_ok=True)

HF_REPO_ID = "facebook/DeFormer"
AVAILABLE_MODELS = {
    "deformer_m.pt": {
        "name": "DeFormer-M (Best Quality, 152.5M)",
        "description": "Highest SDR across all 12 stems",
        "params": "152.5M",
    },
    "deformer_s.pt": {
        "name": "DeFormer-S (Fast, 46.0M)",
        "description": "3x faster, great quality",
        "params": "46.0M",
    },
    "deformer_paper_adv.pt": {
        "name": "DeFormer Paper + Adv (155.8M)",
        "description": "Adversarially fine-tuned paper model",
        "params": "155.8M",
    },
    "deformer_paper.pt": {
        "name": "DeFormer Paper (155.8M)",
        "description": "Base paper checkpoint",
        "params": "155.8M",
    },
}

ALL_STEMS = [
    "drums",
    "bass",
    "vocals",
    "piano",
    "ac_guitar",
    "e_guitar",
    "wind",
    "pitched_perc",
    "keys",
    "sitar",
    "sfx",
    "strings",
]


def emit(event_type: str, **payload) -> None:
    """Emit a JSON line event to stdout and flush immediately."""
    msg = {"type": event_type, **payload}
    print(json.dumps(msg, ensure_ascii=False), flush=True)


def find_ffmpeg() -> Optional[str]:
    """Locate ffmpeg binary on macOS."""
    for candidate in (
        shutil.which("ffmpeg"),
        "/opt/homebrew/bin/ffmpeg",
        "/usr/local/bin/ffmpeg",
    ):
        if candidate and Path(candidate).is_file():
            return candidate
    return None


def patch_deformer_for_mps() -> None:
    """Patch DeFormer._body_autocast so non-CUDA devices (MPS/CPU) use nullcontext."""
    import torch
    from deformer.model.deformer import DeFormer

    def _safe_body_autocast(self, x: torch.Tensor):
        if x.is_cuda:
            return torch.autocast("cuda", dtype=torch.bfloat16, enabled=True)
        return contextlib.nullcontext()

    DeFormer._body_autocast = _safe_body_autocast


def get_checkpoint_path(model_name: str) -> Optional[Path]:
    """Return local path if checkpoint exists in MODELS_DIR or HF cache."""
    local_path = MODELS_DIR / model_name
    if local_path.is_file() and local_path.stat().st_size > 10_000_000:
        return local_path
    # Check custom absolute path
    custom = Path(model_name)
    if custom.is_file():
        return custom
    # Check HF cache without network
    try:
        from huggingface_hub import hf_hub_download

        cached = hf_hub_download(
            repo_id=HF_REPO_ID,
            filename=model_name,
            local_files_only=True,
        )
        return Path(cached)
    except Exception:
        return None


def cmd_status(_args: argparse.Namespace) -> None:
    """Report environment, device, HF token, and downloaded models."""
    import torch
    from huggingface_hub import get_token

    models_status = {}
    for fname, meta in AVAILABLE_MODELS.items():
        p = get_checkpoint_path(fname)
        models_status[fname] = {
            **meta,
            "downloaded": p is not None,
            "path": str(p) if p else None,
        }

    emit(
        "status",
        mps_available=bool(torch.backends.mps.is_available()),
        has_hf_token=bool(get_token() or os.environ.get("HF_TOKEN")),
        ffmpeg=find_ffmpeg(),
        models_dir=str(MODELS_DIR),
        models=models_status,
    )


def cmd_set_token(args: argparse.Namespace) -> None:
    """Save Hugging Face token locally."""
    from huggingface_hub import login

    token = args.token.strip()
    if not token:
        emit("error", message="Token cannot be empty.")
        sys.exit(1)
    login(token=token, add_to_git_credential=False)
    emit("token_saved", ok=True)


def ensure_checkpoint(model_name: str, token: Optional[str] = None) -> Path:
    """Return local checkpoint immediately, or download from HF if missing."""
    existing = get_checkpoint_path(model_name)
    if existing is not None:
        return existing

    from huggingface_hub import get_hf_file_metadata, hf_hub_download, hf_hub_url
    from huggingface_hub.errors import GatedRepoError, HfHubHTTPError

    etag_file = MODELS_DIR / f".{model_name}.etag"
    active_token = token or os.environ.get("HF_TOKEN") or None

    emit("stage", stage="downloading", message=f"Downloading {model_name} from Hugging Face...")
    try:
        downloaded = hf_hub_download(
            repo_id=HF_REPO_ID,
            filename=model_name,
            token=active_token,
            local_dir=str(MODELS_DIR),
        )
        try:
            url = hf_hub_url(repo_id=HF_REPO_ID, filename=model_name)
            meta = get_hf_file_metadata(url, token=active_token, timeout=5)
            if getattr(meta, "etag", None):
                etag_file.write_text(meta.etag)
        except Exception:
            pass
        return Path(downloaded)
    except GatedRepoError as exc:
        emit(
            "error",
            code="GATED_REPO",
            message=(
                "Access to facebook/DeFormer requires accepting the license on "
                "https://huggingface.co/facebook/DeFormer and providing a Hugging Face token."
            ),
            detail=str(exc),
        )
        sys.exit(2)
    except HfHubHTTPError as exc:
        emit("error", code="HF_HTTP_ERROR", message=f"Hugging Face download failed: {exc}")
        sys.exit(2)


def cmd_check_updates(_args: argparse.Namespace) -> None:
    """Check Hugging Face ETags for locally downloaded models and update if changed."""
    from huggingface_hub import get_hf_file_metadata, hf_hub_download, hf_hub_url

    updated: List[str] = []
    for model_name in ("deformer_m.pt", "deformer_s.pt"):
        local_path = get_checkpoint_path(model_name)
        if local_path is None or local_path.parent != MODELS_DIR:
            continue
        etag_file = MODELS_DIR / f".{model_name}.etag"
        try:
            url = hf_hub_url(repo_id=HF_REPO_ID, filename=model_name)
            meta = get_hf_file_metadata(url, timeout=5)
            remote_etag = getattr(meta, "etag", None) or ""
            local_etag = etag_file.read_text().strip() if etag_file.is_file() else ""
            if remote_etag and not local_etag:
                etag_file.write_text(remote_etag)
            elif remote_etag and remote_etag != local_etag:
                hf_hub_download(
                    repo_id=HF_REPO_ID,
                    filename=model_name,
                    local_dir=str(MODELS_DIR),
                    force_download=True,
                )
                etag_file.write_text(remote_etag)
                updated.append(model_name)
        except Exception:
            continue

    emit("updates_checked", updated=updated)


def cmd_download(args: argparse.Namespace) -> None:
    """Download a specific checkpoint."""
    path = ensure_checkpoint(args.model, args.token)
    emit("downloaded", model=args.model, path=str(path))


def load_audio_any_format(input_path: Path, target_sr: int = 44100):
    """Load audio via soundfile, falling back to ffmpeg for MP3/M4A/AAC/OGG/MP4."""
    import soundfile as sf
    import torch
    import numpy as np

    try:
        data, sr = sf.read(str(input_path), dtype="float32", always_2d=True)
        wav = torch.from_numpy(np.ascontiguousarray(data.T))
        return wav, int(sr)
    except Exception:
        ffmpeg = find_ffmpeg()
        if not ffmpeg:
            raise RuntimeError(
                f"Cannot read {input_path.suffix} natively and ffmpeg was not found."
            )
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
            tmp_wav = Path(tmp.name)
        try:
            cmd = [
                ffmpeg,
                "-y",
                "-i",
                str(input_path),
                "-vn",
                "-acodec",
                "pcm_f32le",
                "-ar",
                str(target_sr),
                "-ac",
                "2",
                str(tmp_wav),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            if res.returncode != 0:
                raise RuntimeError(f"ffmpeg decode failed: {res.stderr[-400:]}")
            data, sr = sf.read(str(tmp_wav), dtype="float32", always_2d=True)
            wav = torch.from_numpy(np.ascontiguousarray(data.T))
            return wav, int(sr)
        finally:
            tmp_wav.unlink(missing_ok=True)


def save_stem(
    wav_tensor,
    sample_rate: int,
    out_path: Path,
    fmt: str,
) -> Path:
    """Save a stem tensor [C, N] in the requested format (wav16, wav24, wav32, flac, mp3)."""
    import soundfile as sf

    out_path.parent.mkdir(parents=True, exist_ok=True)
    audio_np = wav_tensor.detach().float().cpu().numpy().T

    # Peak-safe clipping only if exceeding [-1, 1] for integer/lossy formats
    if fmt in ("wav16", "wav24", "flac", "mp3"):
        peak = float(abs(audio_np).max()) if audio_np.size else 0.0
        if peak > 0.999:
            audio_np = audio_np * (0.999 / peak)

    if fmt == "wav16":
        sf.write(str(out_path), audio_np, sample_rate, subtype="PCM_16")
    elif fmt == "wav32":
        sf.write(str(out_path), audio_np, sample_rate, subtype="FLOAT")
    elif fmt == "wav24":
        sf.write(str(out_path), audio_np, sample_rate, subtype="PCM_24")
    elif fmt == "flac":
        sf.write(str(out_path), audio_np, sample_rate, subtype="PCM_16")
    elif fmt == "mp3":
        ffmpeg = find_ffmpeg()
        if not ffmpeg:
            raise RuntimeError("ffmpeg is required for MP3 export.")
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
            tmp_wav = Path(tmp.name)
        try:
            sf.write(str(tmp_wav), audio_np, sample_rate, subtype="FLOAT")
            res = subprocess.run(
                [ffmpeg, "-y", "-i", str(tmp_wav), "-b:a", "320k", str(out_path)],
                capture_output=True,
                text=True,
            )
            if res.returncode != 0:
                raise RuntimeError(f"ffmpeg mp3 encode failed: {res.stderr[-300:]}")
        finally:
            tmp_wav.unlink(missing_ok=True)
    else:
        raise ValueError(f"Unsupported format: {fmt}")

    return out_path


def separate_window_optimized(
    model,
    chunk_cpu,
    device: str,
    slot_indices: List[int],
    include_instrumental: bool,
):
    """Run one 4s window [1, C, seg] -> dict of {slot_idx: [C, seg]} plus optional 'instrumental'.

    Optimised for Apple Silicon MPS:
    - STFT / iSTFT on CPU (avoids slow MPS complex fallback).
    - float16 autocast on MPS (~2.6x faster on M1/M2/M3/M4 GPU).
    - Short GPU dispatches (per-block sync in De-Mix + 1-slot-at-a-time decoding)
      so macOS WindowServer stays responsive and only requested stems are decoded.
    """
    import torch
    import torch.nn.functional as F

    B, C, L = chunk_cpu.shape
    pad = model.cfg.stft_padding()
    w_cpu = torch.ones(model.cfg.nfft, dtype=torch.float32)

    # 1. STFT on CPU -> [B, 2C, F, T]
    xp = F.pad(chunk_cpu.float(), (0, pad))
    spec_c = torch.stft(
        xp.reshape(B * C, -1),
        model.cfg.nfft,
        model.cfg.hop_size,
        window=w_cpu,
        normalized=True,
        return_complex=True,
    )
    spec = (
        torch.view_as_real(spec_c)
        .permute(0, 3, 1, 2)
        .reshape(B, 2 * C, *spec_c.shape[-2:])
        .to(device)
    )

    use_fp16 = device == "mps"
    ac_ctx = torch.autocast("mps", dtype=torch.float16) if use_fp16 else contextlib.nullcontext()

    def _decode_single_slot(xk, levels, slot_idx: Optional[int], summed: bool = False):
        for fusion, upsample, (skip, sizes, sizes_in) in zip(
            model.fusions, model.upsamplers, reversed(levels)
        ):
            xk = fusion(xk, skip)
            if summed and hasattr(upsample, "forward_summed"):
                xk = upsample.forward_summed(xk, sizes, sizes_in)
            elif slot_idx is not None and hasattr(upsample, "slots"):
                xk = upsample.slots[slot_idx](xk, sizes, sizes_in)
            else:
                xk = upsample(xk, sizes, sizes_in)
        return xk.float().cpu()

    def _istft_cpu(spec_tensor):
        # spec_tensor: [1, 2C, F, T] -> [C, L]
        F_, T = spec_tensor.shape[-2:]
        sc = spec_tensor.float().reshape(-1, 2, F_, T).permute(0, 2, 3, 1).contiguous()
        wav = torch.istft(
            torch.view_as_complex(sc),
            model.cfg.nfft,
            model.cfg.hop_size,
            window=w_cpu,
            normalized=True,
        )
        return wav.view(C, -1)[..., :L]

    with torch.no_grad():
        with ac_ctx:
            latent, levels = model._encode(spec)
            if device == "mps":
                torch.mps.synchronize()

            # Run De-Mix bottleneck block-by-block with brief yields so GPU doesn't freeze macOS UI
            bn = model.bottleneck
            Bb, Cb, Fr, T = latent.shape
            h = bn.expand(latent.permute(0, 2, 3, 1)).view(Bb, Fr, T, bn.n_slots, bn.width)
            h = h.permute(0, 3, 1, 2, 4) + bn.embed
            for block in bn.blocks:
                h = block(h)
                if device == "mps":
                    torch.mps.synchronize()
                    time.sleep(0.005)
            slots = bn.contract(h) * bn.affine_scale + bn.affine_shift  # [1, K, Fr, T, C]
            slots_c = slots.permute(0, 1, 4, 2, 3)  # [1, K, C, Fr, T]

            # Decide which slot indices we actually need to decode
            vocals_idx = model.cfg.sources.index("vocals")
            need_indices = set(slot_indices)
            # If user wants instrumental AND all 12 stems aren't all requested, we can either
            # decode all non-vocal stems or use exact sum if all 12 are requested.
            all_non_vocal = [idx for idx in range(model.n_slots) if idx != vocals_idx]
            decode_all_for_inst = include_instrumental and (len(need_indices) > 3)
            if decode_all_for_inst:
                need_indices.update(all_non_vocal)

            decoded_specs: Dict[int, torch.Tensor] = {}
            for k in sorted(need_indices):
                decoded_specs[k] = _decode_single_slot(slots_c[:, k], levels, slot_idx=k)
                if device == "mps":
                    torch.mps.synchronize()

            inst_spec = None
            if include_instrumental and not decode_all_for_inst:
                # Fast exact-latent instrumental decode in a single pass (saves 10 decoder runs!)
                non_vocal_sum = sum(slots[:, idx] for idx in all_non_vocal)  # [1, Fr, T, C]
                inst_spec = _decode_single_slot(
                    non_vocal_sum.permute(0, 3, 1, 2), levels, slot_idx=None, summed=True
                )
                if device == "mps":
                    torch.mps.synchronize()

    out_wavs: Dict[str, torch.Tensor] = {}
    for k in slot_indices:
        out_wavs[model.cfg.sources[k]] = _istft_cpu(decoded_specs[k])

    if include_instrumental:
        if decode_all_for_inst:
            inst_wav = sum(_istft_cpu(decoded_specs[k]) for k in all_non_vocal)
            out_wavs["instrumental"] = inst_wav
        else:
            out_wavs["instrumental"] = _istft_cpu(inst_spec)

    if device == "mps":
        torch.mps.empty_cache()

    return out_wavs


def cmd_separate(args: argparse.Namespace) -> None:
    """Separate an audio file into up to 12 stems with live JSON progress."""
    import torch
    import torchaudio

    # Lower process priority and limit CPU threads so macOS UI & mouse stay responsive
    try:
        os.nice(12)
    except OSError:
        pass
    torch.set_num_threads(max(1, min(4, (os.cpu_count() or 4) // 2)))

    patch_deformer_for_mps()
    from deformer.inference import Separator, load_model

    input_path = Path(args.input).expanduser().resolve()
    if not input_path.is_file():
        emit("error", message=f"Input file not found: {input_path}")
        sys.exit(1)

    device = args.device
    if device == "auto":
        device = "mps" if torch.backends.mps.is_available() else "cpu"

    ckpt_path = ensure_checkpoint(args.model, args.token)

    emit("stage", stage="loading_model", message=f"Loading {args.model} on {device.upper()}...")
    t_start = time.time()
    model = load_model(ckpt_path, device=device)
    separator = Separator(model, overlap=args.overlap, batch_size=1)

    emit("stage", stage="loading_audio", message=f"Decoding {input_path.name}...")
    wav, orig_sr = load_audio_any_format(input_path, target_sr=model.cfg.sample_rate)

    # Normalize to stereo at model sample rate
    wav = wav.float().reshape(-1, wav.shape[-1])
    if wav.shape[0] == 1 and model.cfg.audio_channels == 2:
        wav = wav.repeat(2, 1)
    elif wav.shape[0] > 2:
        wav = wav[:2]

    n_orig = wav.shape[-1]
    if orig_sr != model.cfg.sample_rate:
        wav_model = torchaudio.functional.resample(wav, orig_sr, model.cfg.sample_rate)
    else:
        wav_model = wav

    selected_stems = [
        s.strip() for s in args.stems.split(",") if s.strip() and s.strip() in model.cfg.sources
    ] if args.stems else list(model.cfg.sources)
    slot_indices = [model.cfg.sources.index(s) for s in selected_stems]
    output_keys = list(selected_stems) + (["instrumental"] if args.include_instrumental else [])

    # Windowed overlap-add with per-window progress reporting
    seg = model.cfg.segment_samples
    n_model = wav_model.shape[-1]
    wav_padded = torch.nn.functional.pad(wav_model.float().cpu(), (0, max(0, seg - n_model)))
    starts = separator._window_starts(wav_padded.shape[-1])
    total_windows = len(starts)

    weight = torch.hann_window(seg, periodic=True).clamp_min(1e-2)
    acc = {k: torch.zeros(wav_padded.shape[0], wav_padded.shape[-1]) for k in output_keys}
    norm = torch.zeros(wav_padded.shape[-1])

    emit(
        "stage",
        stage="separating",
        message=f"Separating ({len(output_keys)} stems, {total_windows} chunks)...",
    )
    emit("progress", done=0, total=total_windows, percent=0)

    for idx_w, s in enumerate(starts):
        chunk_cpu = wav_padded[:, s : s + seg].unsqueeze(0)
        stems_dict = separate_window_optimized(
            model,
            chunk_cpu,
            device=device,
            slot_indices=slot_indices,
            include_instrumental=args.include_instrumental,
        )
        for k, stem_wav in stems_dict.items():
            acc[k][..., s : s + seg] += stem_wav * weight
        norm[s : s + seg] += weight
        done = idx_w + 1
        pct = int(round(100 * done / max(1, total_windows)))
        emit("progress", done=done, total=total_windows, percent=pct)
        time.sleep(0.02)

    # Output directory: <out_dir>/<track_stem>/
    out_root = Path(args.out_dir).expanduser().resolve() / input_path.stem
    out_root.mkdir(parents=True, exist_ok=True)
    ext = "wav" if args.format in ("wav16", "wav24", "wav32") else args.format

    emit("stage", stage="exporting", message="Saving stems...")
    written_files: List[Dict[str, str]] = []

    norm_safe = norm.clamp_min(1e-8)
    for key in output_keys:
        sig = (acc[key] / norm_safe)[..., :n_model]
        if orig_sr != model.cfg.sample_rate:
            sig = torchaudio.functional.resample(sig, model.cfg.sample_rate, orig_sr)
        sig = sig[..., :n_orig].contiguous()
        file_path = out_root / f"{key}.{ext}"
        save_stem(sig, orig_sr, file_path, args.format)
        written_files.append({"stem": key, "path": str(file_path)})

    elapsed = round(time.time() - t_start, 2)
    emit(
        "done",
        output_dir=str(out_root),
        elapsed_seconds=elapsed,
        sample_rate=orig_sr,
        files=written_files,
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="DeFormer Studio backend")
    sub = parser.add_subparsers(dest="command", required=True)

    p_status = sub.add_parser("status")
    p_status.set_defaults(func=cmd_status)

    p_tok = sub.add_parser("set-token")
    p_tok.add_argument("--token", required=True)
    p_tok.set_defaults(func=cmd_set_token)

    p_dl = sub.add_parser("download")
    p_dl.add_argument("--model", default="deformer_m.pt")
    p_dl.add_argument("--token", default=None)
    p_dl.set_defaults(func=cmd_download)

    p_upd = sub.add_parser("check-updates")
    p_upd.set_defaults(func=cmd_check_updates)

    p_sep = sub.add_parser("separate")
    p_sep.add_argument("--input", required=True)
    p_sep.add_argument("--out-dir", required=True)
    p_sep.add_argument("--model", default="deformer_m.pt")
    p_sep.add_argument("--stems", default=",".join(ALL_STEMS))
    p_sep.add_argument("--overlap", type=float, default=0.5)
    p_sep.add_argument("--batch-size", type=int, default=1)
    p_sep.add_argument("--device", default="auto", choices=["auto", "mps", "cpu"])
    p_sep.add_argument("--format", default="wav24", choices=["wav16", "wav24", "wav32", "flac", "mp3"])
    p_sep.add_argument("--include-instrumental", action="store_true")
    p_sep.add_argument("--token", default=None)
    p_sep.set_defaults(func=cmd_separate)

    args = parser.parse_args()
    try:
        args.func(args)
    except Exception as exc:
        emit("error", message=str(exc))
        sys.exit(1)


if __name__ == "__main__":
    main()
