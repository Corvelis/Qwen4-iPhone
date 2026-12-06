# Pocket Qwen4

[日本語](README.md) · **English**

Pocket Qwen4 is an unofficial project for running Qwen4 35B-A3B on iPhone. Use the `PocketQwen` Swift package in your own app, or try text conversations and questions about photos in the Flutter sample.

## Offline demos

Recorded on an iPhone 17 Pro in airplane mode.

### Text conversation

https://github.com/user-attachments/assets/0255c1a6-4f0f-4ffe-939c-6733d75698bb

### Camera and photo question

https://github.com/user-attachments/assets/3dc95bae-7620-43b0-863a-1dafef16eed6

## Requirements

- Inference requires a physical iPhone with sufficient memory available to the app. Tested on iPhone 17 Pro. The deployment target is iOS 18.
- The current version checks for at least 11 GiB of physical memory and 5 GiB of memory available to the app when loading the model.
- Builds have been verified on an Apple silicon Mac with Xcode 27.2. The Swift package and Flutter sample also build for iPhone with Xcode 27.0 beta using prebuilt Metal libraries. You can test the UI and API in the iOS simulator.
- For a fresh model download, allow about 31–37 GB of free space, depending on the model and whether you include vision.

## Use from Swift

The package includes its native framework and Metal libraries. It requires Swift tools 6.0 or later.

1. In Xcode, choose **File → Add Package Dependencies**, enter this repository's URL, and add **PocketQwen** to your iOS app target. For a checkout on disk, use **Add Local**.
2. Add the [Increased Memory Limit entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) to the app target and select your signing team.
3. Provide local file URLs for a compatible Qwen4 GGUF (`qwen4exp`). Supply every text shard in order. To use photos, also supply the matching vision `mmproj` GGUF. Keep any security-scoped file access open while the session uses the files.

```swift
import Foundation
import PocketQwen

func askQwen(
    textShards: [URL],
    visionProjector: URL?,
    question: String,
    photo: URL? = nil
) async throws -> QwenResponse {
    let files = try QwenModelFiles(textShards: textShards, visionProjector: visionProjector)
    let session = QwenSession(model: files)
    return try await session.generate([
        .system("Reply in the user's language."),
        .user(question, image: photo),
    ])
}
```

Read `response.text` for the reply. Pass `onToken` to `generate` to receive text on a background queue as it is generated. Cancel the calling task to stop generation. Each request supports one photo.

Reuse one `QwenSession` across turns and pass the conversation messages with each request. Use `prepare()` to load the model ahead of time and `await session.release()` to free model memory. Pass `QwenOptions` to change context length, output length, thinking, sampling, or photo size. The default context is 2,048 tokens. The experimental `tokens128K` option uses an 8-bit KV cache.

## Run the Flutter sample

Install Flutter 3.32.4, CocoaPods, and an Xcode Metal Toolchain that supports Metal Shading Language 4.0. Run the following commands from the repository root.

```bash
./scripts/prepare.sh
open ios/Runner.xcworkspace
```

In Xcode, select your signing team and set a unique bundle identifier. Select your iPhone and run the app. Use a Release build to measure inference performance.

Keep the iPhone online when first launching a development build for [Apple's signing verification](https://developer.apple.com/help/account/provisioning-profiles/provisioning-profile-updates/). After downloading a model, you can use it offline.

<img src="docs/pocket-qwen-iphone.png" width="330" alt="Pocket Qwen4 chat screen">

1. Open **Models** and download a text model. Choose **Get text and vision** to include photo support. To use your own model, select all its text shards together with **Choose GGUF files**. Add the matching projector with **Choose mmproj** for photos.
2. Open **Chat** to send a message. The photo button lets you pick a photo or take one with the camera.
3. Open **Settings** to change the system prompt, generation settings, or photo size. Tap **Save** to apply your changes.
4. To remove downloaded files, open **Models** and choose **Delete model** or **Delete vision**.

| Model | Free space for text | Free space for text and vision |
| --- | ---: | ---: |
| UD-IQ3_S | 30.81 GB | 31.71 GB |
| UD-Q4_K_M | 36.18 GB | 37.08 GB |
| JA-NoZhLeak | 33.04 GB | 33.94 GB |

## Build and test

To rebuild the Swift package's native framework from source, install Xcode with a Metal Toolchain that supports Metal Shading Language 4.0, Python 3, and CocoaPods. Then run the following commands.

```bash
python3 scripts/build_swift_framework.py
xcodebuild -scheme PocketQwen -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

For Swift package tests, select the **PocketQwen** scheme and an available iOS simulator in Xcode, then choose **Product → Test**. For the Flutter sample, run `flutter analyze` and `flutter test` after preparing the project.

## Licenses and models

The app and its Swift and Flutter interfaces use [Apache-2.0](LICENSE). The inference engine includes [MIT-licensed llama.cpp and ggml code](packages/qwen_runtime/ios/third_party/llama.cpp/LICENSE). See [NOTICE](NOTICE) and [source attribution](packages/qwen_runtime/ios/third_party/llama.cpp/UPSTREAM.md) for bundled components.

Get compatible GGUF files from [Unsloth](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) or the Japanese-adjusted [JA-NoZhLeak distribution](https://huggingface.co/mattyatea/Qwen4-35B-A3B-UD-IQ4_XS-JA-NoZhLeak-GGUF). The sample app verifies its downloads against fixed SHA-256 checksums. The original weights are from the [Qwen Team](https://huggingface.co/Qwen/Qwen4-35B-A3B/blob/main/LICENSE).

[Changelog](CHANGELOG.md)
