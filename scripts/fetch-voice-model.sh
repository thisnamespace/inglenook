#!/bin/bash
# Fetches the speech model, its voices and the pronunciation dictionaries into VoiceModel/, which
# git ignores, so project.yml can copy them into the app. A build step on a Mac, never the app: the
# app has no network code for its voice, and speaks with Apple's voice if VoiceModel/ was missing.
#
#   scripts/fetch-voice-model.sh            the 8-bit model (about 83 MB), the default
#   scripts/fetch-voice-model.sh --half     the larger "FP16" export (about 325 MB), to compare by ear
#   scripts/fetch-voice-model.sh --check    checks what is already there, downloads nothing
#
# Every file is pinned by commit and checked by SHA-256, so a changed file upstream fails the
# script rather than reaching the app. It downloads from Hugging Face and GitHub, and sends
# nothing but the requests for these public files.
#
# Sources, all Apache-2.0 (the notices are in Settings, About, Acknowledgements):
#   Kokoro-82M by hexgrad, as converted to Core ML by soniqo (aufklarer on Hugging Face)
#   misaki's main ("gold") British and American dictionaries by hexgrad. Not the "silver" ones,
#   which were made with espeak-ng (Michael's answer 56, 26 Dec 2026).
set -euo pipefail

cd "$(dirname "$0")/.."

size=int8
check_only=no
for arg in "$@"; do
  case "$arg" in
    --half) size=half ;;
    --check) check_only=yes ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

out=VoiceModel
int8_repo="https://huggingface.co/aufklarer/Kokoro-82M-CoreML-INT8/resolve/4ef656f55554ceb242ed11febbdbbffd60dd5938"
half_repo="https://huggingface.co/aufklarer/Kokoro-82M-CoreML/resolve/d21aa979562ed8c0f4ff6b9e64807cef8e7a38e4"
misaki="https://raw.githubusercontent.com/hexgrad/misaki/fba1236595f2d2bf21d414ba6e57d25256afada3"

# The speech model itself, one per size.
int8_model() {
  cat <<'EOF'
7c16110918bf9d258405db8df5dbe87a5b3f2b457976a286b1d54ba8edae93ec kokoro_5s.mlmodelc/analytics/coremldata.bin
0b4c112a5df1467e20d7aa185f4a39dbc622126c5373eac047d571ee9afb6d3b kokoro_5s.mlmodelc/coremldata.bin
7107c20e7e3fc651b041571a1fad02531540f2f2e9c58229c261df3822ebb463 kokoro_5s.mlmodelc/model.mil
2dfc4610bdac87159e33e6f3d3c011c110928f89916d9a59621eff48e7523c6a kokoro_5s.mlmodelc/weights/weight.bin
EOF
}
half_model() {
  cat <<'EOF'
44b885fee34be42cbdfa9dc5b187aa5e5025e08f87f953902f7c725c83411f23 kokoro_5s.mlmodelc/analytics/coremldata.bin
30ddb81e4ad4808035f7e37a6e9c6bbaf64720769de074ea732a99c26bb2b37e kokoro_5s.mlmodelc/coremldata.bin
da18c50b27bdb712c23ea5d1eee42b91c34528f1ace21749872c176f3b834c2f kokoro_5s.mlmodelc/model.mil
f74a5ee806a3a3111a86c7ac56268c6689f13c5761471307937281f5a23ee84f kokoro_5s.mlmodelc/weights/weight.bin
EOF
}

# The same in both repositories: the fallback for words in no dictionary, the vocabularies, and
# the twelve English voices BuiltInVoice lists (the four graded D are left out, answer 61).
shared() {
  cat <<'EOF'
dbf1767747fdc188222d467a45b04608b396c76c71db3abb18a5fb3680ef9827 G2PDecoder.mlmodelc/analytics/coremldata.bin
607e960f19b4d9a30317a5a11869fcce84b300a909fcab2cc756c0d98e2dacd9 G2PDecoder.mlmodelc/coremldata.bin
e54e98484fd60d26f22fd3c4e7fe87b0d92a5d2de1f958cc3c4bb36d4ae06a44 G2PDecoder.mlmodelc/metadata.json
fe647c598e0d9454d360b8ee49a59ae57ca147fc5330863ba84ccb90dce482ad G2PDecoder.mlmodelc/model.mil
cbaeb4e743359f607ab161af0c6d8a817462fdaec622ee788ef8ef952c5f8214 G2PDecoder.mlmodelc/weights/weight.bin
cf7fbd7e7a65529b2d2bf3941e458a0ab6dff7a298bf48e205a1727c81c26a99 G2PEncoder.mlmodelc/analytics/coremldata.bin
0f14d46ca9fd06c68b4717294575b2b99449e67d40b7a2c56f926bf05cd90b11 G2PEncoder.mlmodelc/coremldata.bin
c8e0cfd7f494ac1b3662ff8f1914b2b45f79ffb2791724cdc0576981996732e1 G2PEncoder.mlmodelc/metadata.json
8c617e569f37286b056dad800d862dc145be9a95fa9ed43857bb646ba199d7da G2PEncoder.mlmodelc/model.mil
6926bcd2827d21fec82839487b987e06f85fd8a6a5bb896bc4f6062461d014ec G2PEncoder.mlmodelc/weights/weight.bin
295ed64b86c2820cd665b0602ae50c6947c0e82ac643082873e0be87dca282ce g2p_vocab.json
433690ab1da1256639c00179e7961a9e9f50ec91077a9c0877107c14e04fb989 vocab_index.json
3fee6c5728f669f8b3bbca31cca30ebfee6fb00723f5fce3f2c7d47bcaa14a36 voices/af_bella.json
c00984469c315ee8709bebb8ea0bd8321eae2d952f6db7c6214d660028d01ed2 voices/af_heart.json
04a2662bd077ce4676f6d755fce9abaac6667e0f656924fa18b59701c60a47ab voices/af_nicole.json
35cc117b08d1550806b9760f916ed1bbf64a31c5791e35111a9914e40899845c voices/af_sarah.json
b2f6cc029ed9bbfd227e5bb3ebb242adbf1c09ed291a8d831922db9e0669d9f6 voices/am_fenrir.json
df8ba32be906749caee1be1d26ad5f913bae14fdaefbda03da17fe50da3f4827 voices/am_michael.json
11c60b69722445e9490bc55449f66cd189f7969656ef3ca7ca6ed1a75c8587df voices/am_puck.json
170694d56013cafeea73f547d671152033e5e5e7efef861d6c9be0ea0b5f4549 voices/bf_emma.json
82496256eb3a72b3f0b54d2408f1c85a35bf67a1c2a55c5c26ef1f1a63aed635 voices/bf_isabella.json
e811d47125e1165430e7b7cd5f61fe68835c04f42a3da384dcc796a2b47e17e2 voices/bm_fable.json
e540f0cd8bc1f08fe1705307d9782c5ca75caff690088b848fc5122faa403729 voices/bm_george.json
b7a375a3e7cfb9f459e74a2c1d5b56aae8ced84aa95ab61b8df3089e20e752cf voices/bm_lewis.json
EOF
}

dictionaries() {
  cat <<'EOF'
29e62f4b60261c88f7f3c2c7811ca3825978948090b72d2b27d565b729282f71 misaki/data/gb_gold.json
dc414872a49a28ae6c141463d502fd945f3b2fde040484fdc47d00cc4612686f misaki/data/us_gold.json
c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4 LICENSE
EOF
}

sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

# fetch BASE SHA PATH LOCAL: downloads PATH to LOCAL unless it is there with the right checksum.
fetch() {
  local base="$1" want="$2" path="$3" local_path="$4"
  if [ -f "$local_path" ] && [ "$(sha "$local_path")" = "$want" ]; then return 0; fi
  if [ "$check_only" = yes ]; then
    echo "Missing or changed: $local_path" >&2
    return 1
  fi
  mkdir -p "$(dirname "$local_path")"
  curl --fail --silent --show-error --location --retry 3 "$base/$path" -o "$local_path.part"
  local got
  got="$(sha "$local_path.part")"
  if [ "$got" != "$want" ]; then
    rm -f "$local_path.part"
    echo "Checksum differs for $path: expected $want, got $got. Nothing was kept." >&2
    exit 1
  fi
  mv "$local_path.part" "$local_path"
}

failed=0
if [ "$size" = half ]; then model=half_model; repo="$half_repo"; else model=int8_model; repo="$int8_repo"; fi

# A model of the other size is removed first, so only one is ever copied into the app.
if [ "$check_only" = no ] && [ -f "$out/model-size" ] && [ "$(cat "$out/model-size")" != "$size" ]; then
  rm -rf "$out/kokoro_5s.mlmodelc"
fi

while read -r want path; do
  fetch "$repo" "$want" "$path" "$out/$path" || failed=1
done < <($model; shared)

while read -r want path; do
  case "$path" in
    LICENSE) local_path="$out/licences/misaki-LICENSE" ;;
    *) local_path="$out/dictionaries/$(basename "$path")" ;;
  esac
  fetch "$misaki" "$want" "$path" "$local_path" || failed=1
done < <(dictionaries)

if [ "$failed" = 1 ]; then
  echo "Run scripts/fetch-voice-model.sh to fetch what is missing." >&2
  exit 1
fi
[ "$check_only" = yes ] || echo "$size" > "$out/model-size"

echo "Voice model ($(cat "$out/model-size" 2>/dev/null || echo "$size")) is in $out:"
du -sh "$out/kokoro_5s.mlmodelc" "$out/G2PEncoder.mlmodelc" "$out/G2PDecoder.mlmodelc" "$out/voices" "$out/dictionaries" "$out"
echo "Run scripts/setup-mac.sh --no-open so Xcode copies it into the app."
