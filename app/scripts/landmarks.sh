#!/bin/bash
# Assemble an arm64 model pack at build time. No package installation.
set -eu
contents="$1"
if [ "${LILTWING_MODELS:-1}" = 0 ] || [ "$(uname -m)" != arm64 ]; then exit 0; fi
cache=.build/landmarks
mkdir -p "$cache" "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
fetch() {
    local dest="$cache/$1" hash="$2" url="$3"
    if [ ! -f "$dest" ]; then
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$url" -o "$dest.tmp"
        echo "$hash  $dest.tmp" | shasum -a 256 -c -
        mv "$dest.tmp" "$dest"
    fi
    echo "$hash  $dest" | shasum -a 256 -c -
}
fetch runtime.whl 375da7a3b4e4d5ffbcdbef53b849bc51e029c0d8a306da961df43a2964710b31 \
    https://files.pythonhosted.org/packages/7f/28/e8553478aa3690c3c6fe23ea8e75c997742facc8a534b39f978b69a7c01d/mediapipe-1.4.0-py3-none-macosx_11_0_arm64.whl
fetch face.task 64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff \
    https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task
fetch hand.task fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1 \
    https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task
fetch gaze.onnx 8b4fdc4e3da44733c9a82e7776b411e4a39f94e8e285aee0fc85a548a55f7d9f \
    https://github.com/yakhyo/gaze-estimation/releases/download/weights/mobileone_s0_gaze.onnx
fetch gaze-license a4f7998feb5c90555daae4329db61caf7049e6b2706991dc1d9eb2a0923847ae \
    https://raw.githubusercontent.com/yakhyo/gaze-estimation/main/LICENSE
fetch ort.tgz b4d513ab2b26f088c66891dbbc1408166708773d7cc4163de7bdca0e9bbb7856 \
    https://github.com/microsoft/onnxruntime/releases/download/v1.23.2/onnxruntime-osx-arm64-1.23.2.tgz
ort=onnxruntime-osx-arm64-1.23.2
tar -xzf "$cache/ort.tgz" -C "$cache" "./$ort/include"
tar -xOzf "$cache/ort.tgz" "./$ort/lib/libonnxruntime.1.23.2.dylib" >"$contents/Frameworks/libonnxruntime.dylib"
for notice in LICENSE ThirdPartyNotices.txt; do
    tar -xOzf "$cache/ort.tgz" "./$ort/$notice" >"$contents/Resources/ONNXRuntime-$notice"
done
cp "$cache/gaze.onnx" "$contents/Resources/"
cp "$cache/gaze-license" "$contents/Resources/MobileGaze-LICENSE"
unzip -p "$cache/runtime.whl" mediapipe/tasks/c/libmediapipe.dylib >"$contents/Frameworks/libmediapipe.dylib"
unzip -p "$cache/runtime.whl" mediapipe-1.4.0.dist-info/licenses/LICENSE >"$contents/Resources/MediaPipe-LICENSE"
cp "$cache/face.task" "$cache/hand.task" "$contents/Resources/"
clang -arch arm64 -mmacosx-version-min=14.0 -Wall -Werror -O2 -I"$cache/$ort/include" Models/landmarks.c -o "$contents/MacOS/landmarks"
for bin in "$contents/Frameworks/libonnxruntime.dylib" "$contents/Frameworks/libmediapipe.dylib" "$contents/MacOS/landmarks"; do
    if [ -n "${SIGN_ID:-}" ]; then
        codesign --force --options runtime "${TIMESTAMP:---timestamp}" --sign "$SIGN_ID" "$bin"
    else
        codesign --force --sign - "$bin"
    fi
done
