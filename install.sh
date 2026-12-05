#!/bin/bash
# VideoAnalyzer installer for macOS on Apple Silicon.
# Installs missing Homebrew dependencies, obtains the Whisper Large V3 model
# (verified by SHA-256) and links `video-analyzer` into a user-local bin dir.
# It never modifies shell startup files and never uploads anything.
set -euo pipefail
umask 077

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODEL_NAME="ggml-large-v3.bin"
MODEL_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$MODEL_NAME"
# Size and SHA-256 as published by the upstream Hugging Face repository
# (ggerganov/whisper.cpp, LFS metadata for ggml-large-v3.bin).
MODEL_SIZE=3095033483
MODEL_SHA256="64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"

BIN_DIR="$HOME/.local/bin"
MODEL_FILE=""
SKIP_MODEL=0
CHECK_ONLY=0

usage() {
  cat <<USAGE
Usage: ./install.sh [options]
  --check              only report status; install and download nothing
  --model-file PATH    reuse an existing $MODEL_NAME (verified by SHA-256, then linked, never modified)
  --skip-model         do not obtain the model
  --bin-dir DIR        where to link the command (default: \$HOME/.local/bin)
  -h, --help           show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check) CHECK_ONLY=1 ;;
    --skip-model) SKIP_MODEL=1 ;;
    --model-file) [[ $# -ge 2 ]] || { echo "--model-file needs a path" >&2; exit 1; }; MODEL_FILE="$2"; shift ;;
    --bin-dir) [[ $# -ge 2 ]] || { echo "--bin-dir needs a path" >&2; exit 1; }; BIN_DIR="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

info() { echo "==> $*"; }
warn() { echo "WARNING: $*" >&2; }
die()  { echo "ERROR: $*" >&2; exit 1; }

sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }

# --- Platform -------------------------------------------------------------
[[ "$(uname -s)" == "Darwin" ]] || die "only macOS is supported (detected $(uname -s))."
[[ "$(uname -m)" == "arm64" ]] || die "only Apple Silicon is validated (detected $(uname -m))."
info "Platform: macOS $(sw_vers -productVersion) on Apple Silicon"

# --- Homebrew ---------------------------------------------------------------
if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
fi
HAVE_BREW=1
command -v brew >/dev/null 2>&1 || HAVE_BREW=0
if [[ $HAVE_BREW -eq 0 ]]; then
  warn "Homebrew not found. Install it from https://brew.sh, then re-run ./install.sh."
  [[ $CHECK_ONLY -eq 1 ]] || exit 1
fi

# --- Dependencies -----------------------------------------------------------
MISSING=()
need() { # command formula
  if command -v "$1" >/dev/null 2>&1; then
    info "found $1 ($(command -v "$1"))"
  else
    warn "missing $1 (Homebrew formula: $2)"
    MISSING+=("$2")
  fi
}
need ffmpeg ffmpeg
need ffprobe ffmpeg
need whisper-cli whisper-cpp
need python3 python
for c in zip unzip; do
  command -v "$c" >/dev/null 2>&1 && info "found $c ($(command -v "$c"))" || die "$c is missing; it ships with macOS and should be in /usr/bin."
done

if [[ ${#MISSING[@]} -gt 0 ]]; then
  [[ $CHECK_ONLY -eq 0 ]] || { warn "check mode: not installing ${MISSING[*]}"; }
  if [[ $CHECK_ONLY -eq 0 ]]; then
    UNIQUE=($(printf '%s\n' "${MISSING[@]}" | sort -u))
    info "Installing with Homebrew: ${UNIQUE[*]}"
    HOMEBREW_NO_AUTO_UPDATE=1 brew install "${UNIQUE[@]}"
    hash -r
  fi
fi

# --- Capability checks --------------------------------------------------------
CAP_FAIL=0
if command -v whisper-cli >/dev/null 2>&1; then
  WH="$(whisper-cli --help 2>&1 || true)"
  for opt in -otxt -osrt -oj -pp -of; do
    grep -q -- "$opt" <<<"$WH" || { warn "whisper-cli lacks option $opt"; CAP_FAIL=1; }
  done
fi
if command -v ffmpeg >/dev/null 2>&1; then
  FF_FILTERS="$(ffmpeg -hide_banner -filters 2>/dev/null || true)"
  FF_ENC="$(ffmpeg -hide_banner -encoders 2>/dev/null || true)"
  grep -qE '[[:space:]]select[[:space:]]' <<<"$FF_FILTERS" || { warn "ffmpeg lacks the 'select' filter"; CAP_FAIL=1; }
  grep -qE '[[:space:]]showinfo[[:space:]]' <<<"$FF_FILTERS" || { warn "ffmpeg lacks the 'showinfo' filter"; CAP_FAIL=1; }
  grep -q 'pcm_s16le' <<<"$FF_ENC" || { warn "ffmpeg lacks the pcm_s16le encoder"; CAP_FAIL=1; }
  grep -qE '[[:space:]]mjpeg[[:space:]]' <<<"$FF_ENC" || { warn "ffmpeg lacks the mjpeg encoder"; CAP_FAIL=1; }
fi
[[ $CAP_FAIL -eq 0 ]] && info "Capability checks passed" || warn "Capability checks failed; processing may not work."

# --- Local directories --------------------------------------------------------
if [[ $CHECK_ONLY -eq 0 ]]; then
  mkdir -p "$ROOT/models" "$ROOT/results"
  chmod 700 "$ROOT/models" "$ROOT/results"
fi

# --- Model -------------------------------------------------------------------
MODEL_PATH="$ROOT/models/$MODEL_NAME"
MODEL_STATUS="not present"
if [[ $SKIP_MODEL -eq 1 ]]; then
  MODEL_STATUS="skipped by request"
elif [[ -n "$MODEL_FILE" ]]; then
  [[ -f "$MODEL_FILE" ]] || die "model file not found: $MODEL_FILE"
  info "Verifying supplied model (SHA-256)..."
  [[ "$(sha256_of "$MODEL_FILE")" == "$MODEL_SHA256" ]] || die "supplied model does not match the expected SHA-256; refusing to use it."
  if [[ $CHECK_ONLY -eq 1 ]]; then
    MODEL_STATUS="supplied model verified (check mode: not linked)"
  elif [[ -e "$MODEL_PATH" || -L "$MODEL_PATH" ]]; then
    MODEL_STATUS="existing $MODEL_PATH kept (supplied file verified, not linked)"
  else
    ln -s "$(cd -P "$(dirname "$MODEL_FILE")" && pwd)/$(basename "$MODEL_FILE")" "$MODEL_PATH"
    MODEL_STATUS="linked to verified supplied model"
  fi
elif [[ -s "$MODEL_PATH" ]]; then
  info "Verifying existing model (SHA-256)..."
  if [[ "$(sha256_of "$MODEL_PATH")" == "$MODEL_SHA256" ]]; then
    MODEL_STATUS="present and verified"
  else
    die "existing $MODEL_PATH fails SHA-256 verification. Move it aside and re-run."
  fi
elif [[ $CHECK_ONLY -eq 1 ]]; then
  MODEL_STATUS="missing (check mode: not downloading)"
else
  info "Downloading $MODEL_NAME (~2.9 GB) over HTTPS from Hugging Face (ggerganov/whisper.cpp)..."
  TMP="$ROOT/models/.$MODEL_NAME.part"
  trap 'rm -f "$TMP"' EXIT
  rm -f "$TMP"
  curl -fL --proto '=https' --tlsv1.2 --retry 3 -o "$TMP" "$MODEL_URL"
  [[ "$(stat -f %z "$TMP")" -eq "$MODEL_SIZE" ]] || die "downloaded size mismatch; discarding."
  [[ "$(sha256_of "$TMP")" == "$MODEL_SHA256" ]] || die "SHA-256 mismatch; discarding download."
  mv "$TMP" "$MODEL_PATH"
  trap - EXIT
  MODEL_STATUS="downloaded and verified"
fi

# --- Command link --------------------------------------------------------------
LINK_STATUS="not linked (check mode)"
if [[ $CHECK_ONLY -eq 0 ]]; then
  mkdir -p "$BIN_DIR"
  LINK="$BIN_DIR/video-analyzer"
  if [[ -L "$LINK" && "$(readlink "$LINK")" == "$ROOT/video-analyzer" ]]; then
    LINK_STATUS="already linked: $LINK"
  elif [[ -e "$LINK" || -L "$LINK" ]]; then
    warn "$LINK already exists and points elsewhere; not overwriting."
    LINK_STATUS="NOT linked ($LINK exists)"
  else
    ln -s "$ROOT/video-analyzer" "$LINK"
    LINK_STATUS="linked: $LINK"
  fi
  case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo; echo "$BIN_DIR is not on your PATH. To add it for zsh, run:"
       echo "  echo 'export PATH=\"$BIN_DIR:\$PATH\"' >> ~/.zshrc"
       echo "(this installer does not edit shell startup files)";;
  esac
fi

# --- Report ----------------------------------------------------------------------
echo
info "Status"
for c in ffmpeg whisper-cli python3; do
  if command -v "$c" >/dev/null 2>&1; then
    case "$c" in
      ffmpeg) v="$(ffmpeg -version 2>/dev/null | head -1)" ;;
      whisper-cli) v="$(brew list --versions whisper-cpp 2>/dev/null || echo installed)" ;;
      python3) v="$(python3 --version 2>&1)" ;;
    esac
    echo "  $c: $v"
  else
    echo "  $c: MISSING"
  fi
done
echo "  model: $MODEL_STATUS"
echo "  command: $LINK_STATUS"
[[ $CAP_FAIL -eq 0 ]] || exit 1
