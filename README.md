# Pocket Qwen4

**日本語** · [English](README.en.md)

Pocket Qwen4は、iPhone上でQwen4 35B-A3Bを実行する非公式プロジェクトです。Swiftパッケージの `PocketQwen` を組み込んだり、Flutterのサンプルアプリでテキスト会話や画像についての質問を試したりできます。

<a name="offline-demos"></a>

## オフラインでの動作デモ

iPhone 17 Proを機内モードにした状態で収録しました。

### テキスト会話

https://github.com/user-attachments/assets/0255c1a6-4f0f-4ffe-939c-6733d75698bb

### カメラで撮った画像について質問

https://github.com/user-attachments/assets/3dc95bae-7620-43b0-863a-1dafef16eed6

## 動作環境

- 推論には、アプリが十分なメモリを利用できるiPhone実機が必要です。iPhone 17 Proで動作を確認しています。デプロイメントターゲットはiOS 18です。
- 現行版はモデルの読み込み時に、端末の物理メモリが11 GiB以上で、アプリが利用できるメモリが5 GiB以上あることを確認します。
- Appleシリコン搭載のMacとXcode 27.2でビルドを確認しています。Xcode 27.0ベータでも、ビルド済みのMetalライブラリを使ってSwiftパッケージとFlutterサンプルをiPhone向けにビルドできることを確認しています。UIとAPIのテストにはiOSシミュレータも使えます。
- モデルを新規にダウンロードするには、モデルの種類と画像入力の有無に応じて約31〜37 GBの空き容量が必要です。

## Swiftから使う

Swiftパッケージには、ネイティブフレームワークとMetalライブラリが含まれます。Swiftツールチェーン6.0以降が必要です。

1. Xcodeの **File → Add Package Dependencies** でこのリポジトリのURLを指定し、iOSアプリのターゲットに **PocketQwen** を追加します。ローカルにクローン済みの場合は **Add Local** を選びます。
2. アプリのターゲットに [Increased Memory Limitエンタイトルメント](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit)を追加し、署名チームを設定します。
3. 対応するQwen4 GGUF（`qwen4exp`）のローカルファイルURLを指定します。分割モデルは全ファイルを順番に渡します。画像を使う場合は、モデルに対応する `mmproj` のGGUFも渡します。セキュリティスコープ付きURLを使用する場合は、セッションがファイルを使用している間、アクセスを維持してください。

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

回答は `response.text` で取得します。`generate` に `onToken` を渡すと、生成中のテキストをバックグラウンドキューで受け取れます。生成を停止するには呼び出し元のタスクをキャンセルします。画像は1リクエストにつき1枚まで指定できます。

会話を続ける場合は同じ `QwenSession` を使い、各リクエストに会話のメッセージを渡します。先にモデルを読み込むには `prepare()`、モデルが使っているメモリを解放するには `await session.release()` を呼びます。`QwenOptions` でコンテキスト長、最大出力トークン数、Thinking、サンプリング、画像サイズを設定できます。既定のコンテキスト長は2,048トークンです。実験設定の `tokens128K` では8ビットのKVキャッシュを使います。

## Flutterサンプルを動かす

Flutter 3.32.4、CocoaPods、Metal Shading Language 4.0に対応したXcodeのMetal Toolchainを用意してから、リポジトリのルートで次のコマンドを実行します。

```bash
./scripts/prepare.sh
open ios/Runner.xcworkspace
```

Xcodeで署名チームを選び、固有のバンドル識別子を設定します。実行先にiPhoneを選び、アプリを起動します。推論速度を測るときはReleaseビルドを使用してください。

開発ビルドを初めて起動する際は、[Appleの署名検証](https://developer.apple.com/help/account/provisioning-profiles/provisioning-profile-updates/)のためiPhoneをインターネットに接続してください。モデルをダウンロードした後はオフラインで使えます。

<img src="docs/pocket-qwen-iphone.png" width="330" alt="Pocket Qwen4の会話画面">

1. **モデル**を開き、テキストモデルをダウンロードします。写真も使う場合は **画像対応込みで取得** を選びます。手持ちのモデルを使う場合は **GGUFを選ぶ** でテキストモデルの全ファイルをまとめて選択し、画像用のファイルは **画像用mmprojを選ぶ** で指定します。
2. **会話**を開いてメッセージを送ります。写真ボタンから写真を選ぶか、カメラで撮影できます。
3. **設定**でシステムプロンプト、生成設定、画像サイズを変更できます。変更を反映するには **保存** を押します。
4. ダウンロード済みファイルを消すには、**モデル**で **モデルを削除** または **画像用を削除** を選びます。

| モデル | テキスト用に必要な空き容量 | 画像対応込みで必要な空き容量 |
| --- | ---: | ---: |
| UD-IQ3_S | 30.81 GB | 31.71 GB |
| UD-Q4_K_M | 36.18 GB | 37.08 GB |
| JA-NoZhLeak | 33.04 GB | 33.94 GB |

## ビルドとテスト

Swiftパッケージのネイティブフレームワークをソースからビルドするには、XcodeとMetal Shading Language 4.0に対応したMetal Toolchain、Python 3、CocoaPodsを用意して、次のコマンドを実行します。

```bash
python3 scripts/build_swift_framework.py
xcodebuild -scheme PocketQwen -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Swiftパッケージをテストするには、Xcodeで **PocketQwen** スキームと利用可能なiOSシミュレータを選び、**Product → Test** を実行します。Flutterサンプルは、セットアップ後に `flutter analyze` と `flutter test` を実行します。

## ライセンスとモデル

アプリとSwift・Flutterインターフェースは [Apache-2.0](LICENSE) です。推論エンジンには [MITライセンスのllama.cppとggml](packages/qwen_runtime/ios/third_party/llama.cpp/LICENSE) が含まれています。同梱コンポーネントの詳細は [NOTICE](NOTICE) と [ソースの出典](packages/qwen_runtime/ios/third_party/llama.cpp/UPSTREAM.md) を参照してください。

対応するGGUFは [Unsloth](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) または日本語調整版の [JA-NoZhLeak](https://huggingface.co/mattyatea/Qwen4-35B-A3B-UD-IQ4_XS-JA-NoZhLeak-GGUF) から取得できます。サンプルアプリはダウンロードしたファイルをSHA-256チェックサムで照合します。元のモデルの重みは [Qwen Team](https://huggingface.co/Qwen/Qwen4-35B-A3B/blob/main/LICENSE) が配布しています。

[変更履歴](CHANGELOG.ja.md)
