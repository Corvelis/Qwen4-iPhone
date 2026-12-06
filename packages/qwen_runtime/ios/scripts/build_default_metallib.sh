#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ios_dir="$(cd "${script_dir}/.." && pwd)"
metal_root="${ios_dir}/third_party/llama.cpp/ggml/src/ggml-metal"
ggml_root="${ios_dir}/third_party/llama.cpp/ggml/src"
out_dir="${QWEN_METAL_OUTPUT_DIR:-${ios_dir}/Generated}"
module_cache="${TMPDIR:-/tmp}/qwen4-metal-module-cache"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/qwen4-metal.XXXXXX")"
trap 'rm -rf "${build_dir}"' EXIT

library_name=default
target=air64-apple-ios17.0
standard=metal3.1
flat_dir="${out_dir}/kernels"
defines=(-DGGML_METAL_HAS_BF16=1)
case "${1:-}" in
  "") ;;
  --tensor)
    library_name=default-tensor
    target=air64-apple-ios26.0
    standard=metal4.0
    flat_dir="${build_dir}/kernels"
    defines+=(-DGGML_METAL_HAS_TENSOR=1)
    ;;
  *)
    echo "usage: $(basename "$0") [--tensor]" >&2
    exit 2
    ;;
esac

metal_tool="${METAL_TOOL:-}"
metal_link_tool="${METAL_LINK_TOOL:-}"

if [[ -z "${metal_tool}" ]]; then
  metal_tool="$(find /var/run/com.apple.security.cryptexd/mnt -path '*/Metal.xctoolchain/usr/bin/metal' 2>/dev/null | head -1 || true)"
fi

if [[ -z "${metal_tool}" ]]; then
  metal_tool="$(xcrun --sdk iphoneos -f metal 2>/dev/null || true)"
fi

if [[ -z "${metal_tool}" ]]; then
  echo "error: Metal compiler not found. Run: xcodebuild -downloadComponent MetalToolchain" >&2
  exit 1
fi

mkdir -p "${out_dir}" "${flat_dir}" "${module_cache}"

# Flatten each upstream kernel for the runtime source fallback.
ruby "${script_dir}/flatten_metal_sources.rb" "${metal_root}" "${flat_dir}"

air_files=()
for source in "${metal_root}"/kernels/*.metal; do
  name="$(basename "${source}" .metal)"
  air_file="${build_dir}/${name}.air"
  "${metal_tool}" \
    -fmodules-cache-path="${module_cache}" \
    -target "${target}" \
    -std="${standard}" \
    -O3 \
    "${defines[@]}" \
    -I "${ggml_root}" \
    -I "${metal_root}" \
    -x metal -c "${flat_dir}/${name}.metal.txt" \
    -o "${air_file}"
  air_files+=("${air_file}")
done
library="${build_dir}/${library_name}.metallib"
if [[ -n "${metal_link_tool}" ]]; then
  "${metal_link_tool}" "${air_files[@]}" -o "${library}"
else
  "${metal_tool}" -target "${target}" "${air_files[@]}" -o "${library}"
fi
if [[ "$(LC_ALL=C head -c 4 "${library}")" != "MTLB" ]]; then
  echo "error: ${library_name}.metallib is not a Metal shader library" >&2
  exit 1
fi
mv "${library}" "${out_dir}/${library_name}.metallib"
