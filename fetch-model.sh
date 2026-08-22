#!/bin/bash
# Pre-download a WhisperKit Core ML model so Murmur works offline on first run.
#
#   ./fetch-model.sh            # downloads base.en (default)
#   ./fetch-model.sh small.en   # or tiny.en / small.en
#
# Models are pulled from the official argmaxinc/whisperkit-coreml repo and placed
# where WhisperKit looks for them:
#   ~/Documents/huggingface/models/argmaxinc/whisperkit-coreml/openai_whisper-<variant>
set -euo pipefail

VARIANT="${1:-base.en}"
MODEL="openai_whisper-${VARIANT}"
REPO="https://huggingface.co/argmaxinc/whisperkit-coreml"
DEST="${HOME}/Documents/huggingface/models/argmaxinc/whisperkit-coreml"

echo "▸ Fetching ${MODEL} …"
mkdir -p "${DEST}"

if command -v git-lfs >/dev/null 2>&1; then
    TMP="$(mktemp -d)"
    GIT_LFS_SKIP_SMUDGE=1 git clone --no-checkout --depth 1 "${REPO}" "${TMP}/repo"
    (cd "${TMP}/repo" && git sparse-checkout init --cone && git sparse-checkout set "${MODEL}" && git checkout)
    rm -rf "${DEST:?}/${MODEL}"
    mv "${TMP}/repo/${MODEL}" "${DEST}/${MODEL}"
    rm -rf "${TMP}"
    echo "✓ Installed to ${DEST}/${MODEL}"
else
    echo "git-lfs not found. Install it with:  brew install git-lfs && git lfs install"
    echo "Or just launch Murmur — it downloads the model automatically on first use."
    exit 1
fi
