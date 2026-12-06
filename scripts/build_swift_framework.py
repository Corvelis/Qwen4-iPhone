#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parent.parent
NATIVE = ROOT / "packages/qwen_runtime/ios"
FRAMEWORK = "PocketQwenNative"
MINIMUM_IOS = "18.0"


def run(command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def output(command):
    return subprocess.check_output(command, text=True).strip()


def source_patterns(pattern):
    choices = re.search(r"\{([^}]+)\}", pattern)
    if choices is None:
        return [pattern]
    return [pattern.replace(choices[0], choice) for choice in choices[1].split(",")]


def native_build_settings():
    spec = json.loads(output(["pod", "ipc", "spec", str(NATIVE / "qwen_runtime.podspec")]))
    flutter_sources = {"QwenExternalFiles.mm", "QwenRuntimePlugin.mm"}
    sources = sorted({
        source.relative_to(NATIVE)
        for entry in spec["source_files"]
        for pattern in source_patterns(entry)
        for source in NATIVE.glob(pattern)
        if source.suffix in {".c", ".cpp", ".m", ".mm"} and source.name not in flutter_sources
    })
    settings = spec["pod_target_xcconfig"]
    headers = re.findall(r'\$\{PODS_TARGET_SRCROOT\}/([^"]+)', settings["HEADER_SEARCH_PATHS"])
    defines = settings["GCC_PREPROCESSOR_DEFINITIONS"].replace(r'\"', '"').split()[1:]
    frameworks = [framework for framework in spec["frameworks"]
                  if framework not in {"UIKit", "UniformTypeIdentifiers"}]
    return sources, headers, defines, frameworks, spec["libraries"], spec["version"]


def build_framework(scratch, sdk, platform, jobs, settings):
    sources, headers, defines, frameworks, libraries, version = settings
    simulator = sdk == "iphonesimulator"
    target = f"arm64-apple-ios{MINIMUM_IOS}" + ("-simulator" if simulator else "")
    xcrun = ["xcrun", "--sdk", sdk]
    sdk_path = output([*xcrun, "--show-sdk-path"])
    platform_dir = scratch / sdk
    objects = platform_dir / "objects"
    objects.mkdir(parents=True)
    framework = platform_dir / f"{FRAMEWORK}.framework"
    framework.mkdir()

    common_flags = ["-target", target, "-isysroot", sdk_path]
    compile_flags = [
        *common_flags, "-O3", "-DNDEBUG",
        *(f"-D{define}" for define in defines),
        *(f"-I{header}" for header in headers),
    ]

    def compile_source(entry):
        index, source = entry
        destination = objects / f"{index}.o"
        flags = list(compile_flags)
        if source.suffix in {".cpp", ".mm"}:
            flags.append("-std=c++17")
        if source.suffix == ".mm":
            flags.append("-fobjc-arc")
        run([*xcrun, "clang", *flags, "-c", str(source), "-o", str(destination)], cwd=NATIVE)
        return str(destination)

    print(f"Building {FRAMEWORK} for {platform}", flush=True)
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        object_list = list(pool.map(compile_source, enumerate(sources)))

    filelist = platform_dir / "objects.txt"
    filelist.write_text("\n".join(object_list) + "\n")
    run([
        *xcrun, "clang++", *common_flags, "-dynamiclib",
        "-Xlinker", "-install_name", "-Xlinker", f"@rpath/{FRAMEWORK}.framework/{FRAMEWORK}",
        "-Xlinker", "-filelist", "-Xlinker", str(filelist),
        *(argument for name in frameworks for argument in ("-framework", name)),
        *(f"-l{name}" for name in libraries if name != "c++"),
        "-o", str(framework / FRAMEWORK),
    ])
    shutil.rmtree(objects)

    headers_dir = framework / "Headers"
    headers_dir.mkdir()
    shutil.copy2(NATIVE / "Classes/QwenRuntime.h", headers_dir / "QwenRuntime.h")
    modules_dir = framework / "Modules"
    modules_dir.mkdir()
    (modules_dir / "module.modulemap").write_text(
        f'framework module {FRAMEWORK} {{\n  umbrella header "QwenRuntime.h"\n  export *\n}}\n'
    )
    with (framework / "Info.plist").open("wb") as file:
        plistlib.dump({
            "CFBundleDevelopmentRegion": "en",
            "CFBundleExecutable": FRAMEWORK,
            "CFBundleIdentifier": "io.github.corvelis.pocketqwen.native",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": FRAMEWORK,
            "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": version,
            "CFBundleSupportedPlatforms": [platform],
            "CFBundleVersion": "1",
            "MinimumOSVersion": MINIMUM_IOS,
        }, file)
    shutil.copy2(NATIVE / "Resources/PrivacyInfo.xcprivacy", framework / "PrivacyInfo.xcprivacy")
    shutil.copytree(ROOT / "assets/licenses", framework / "Licenses")
    shutil.copy2(ROOT / "NOTICE", framework / "Licenses/NOTICE")
    if not simulator:
        for name in ("default.metallib", "default-tensor.metallib"):
            shutil.copy2(scratch / "metal" / name, framework / name)
    run(["codesign", "--force", "--sign", "-", str(framework)])
    return framework


def main():
    parser = argparse.ArgumentParser(description="Build the native XCFramework used by PocketQwen.")
    parser.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 4))
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")

    destination = ROOT / "Frameworks" / f"{FRAMEWORK}.xcframework"
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pocket-qwen-framework-") as directory:
        scratch = Path(directory)
        metal = scratch / "metal"
        env = {**os.environ, "QWEN_METAL_OUTPUT_DIR": str(metal)}
        shader_build = ["bash", str(NATIVE / "scripts/build_default_metallib.sh")]
        run(shader_build, env=env)
        run([*shader_build, "--tensor"], env=env)

        settings = native_build_settings()
        device = build_framework(scratch, "iphoneos", "iPhoneOS", args.jobs, settings)
        simulator = build_framework(scratch, "iphonesimulator", "iPhoneSimulator", args.jobs, settings)
        candidate = scratch / destination.name
        run([
            "xcodebuild", "-create-xcframework", "-framework", str(device),
            "-framework", str(simulator), "-output", str(candidate),
        ])
        backup = scratch / "previous"
        if destination.exists():
            shutil.move(destination, backup)
        try:
            shutil.move(candidate, destination)
        except OSError:
            if backup.exists():
                shutil.move(backup, destination)
            raise
    print(f"Built Frameworks/{destination.name}")


if __name__ == "__main__":
    main()
