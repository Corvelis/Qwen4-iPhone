Pod::Spec.new do |s|
  s.name = 'qwen_runtime'
  s.version = '0.1.0'
  s.summary = 'On-device Qwen4 text and vision runtime for iOS'
  s.homepage = 'https://github.com/Corvelis/qwen4-iphone'
  s.license = { :type => 'Apache-2.0', :file => '../LICENSE' }
  s.author = 'StackChan Pet Talk contributors'
  s.source = { :path => '.' }

  llama_root = 'third_party/llama.cpp'
  s.source_files = [
    'Classes/QwenRuntime.h',
    'Classes/QwenRuntime.mm',
    'Classes/QwenExternalFiles.h',
    'Classes/QwenExternalFiles.mm',
    'Classes/QwenRuntimePlugin.h',
    'Classes/QwenRuntimePlugin.mm',
    'Classes/build-info.cpp',
    'Classes/llama_sha1.cpp',
    "#{llama_root}/vendor/hash/hash.cpp",
    "#{llama_root}/vendor/hash/sha256/sha256.c",
    "#{llama_root}/vendor/hash/xxhash/xxhash.c",
    "#{llama_root}/include/llama.h",
    "#{llama_root}/src/*.{h,cpp}",
    "#{llama_root}/src/models/*.{h,cpp}",
    "#{llama_root}/common/chat-auto-parser-generator.cpp",
    "#{llama_root}/common/chat-auto-parser-helpers.cpp",
    "#{llama_root}/common/chat-diff-analyzer.cpp",
    "#{llama_root}/common/chat-peg-parser.cpp",
    "#{llama_root}/common/chat.cpp",
    "#{llama_root}/common/common.cpp",
    "#{llama_root}/common/console.cpp",
    "#{llama_root}/common/fit.cpp",
    "#{llama_root}/common/json.cpp",
    "#{llama_root}/common/json-schema-to-grammar.cpp",
    "#{llama_root}/common/log.cpp",
    "#{llama_root}/common/ngram-cache.cpp",
    "#{llama_root}/common/ngram-map.cpp",
    "#{llama_root}/common/ngram-mod.cpp",
    "#{llama_root}/common/peg-parser.cpp",
    "#{llama_root}/common/reasoning-budget.cpp",
    "#{llama_root}/common/sampling.cpp",
    "#{llama_root}/common/speculative.cpp",
    "#{llama_root}/common/trie.cpp",
    "#{llama_root}/common/unicode.cpp",
    "#{llama_root}/common/jinja/lexer.cpp",
    "#{llama_root}/common/jinja/parser.cpp",
    "#{llama_root}/common/jinja/runtime.cpp",
    "#{llama_root}/common/jinja/value.cpp",
    "#{llama_root}/common/jinja/string.cpp",
    "#{llama_root}/common/jinja/caps.cpp",
    "#{llama_root}/tools/mtmd/mtmd.cpp",
    "#{llama_root}/tools/mtmd/mtmd-audio.cpp",
    "#{llama_root}/tools/mtmd/mtmd-image.cpp",
    "#{llama_root}/tools/mtmd/mtmd-helper.cpp",
    "#{llama_root}/tools/mtmd/mtmd-helper-gen.cpp",
    "#{llama_root}/tools/mtmd/clip.cpp",
    "#{llama_root}/tools/mtmd/models/*.cpp",
    "#{llama_root}/ggml/include/*.h",
    "#{llama_root}/ggml/src/ggml.c",
    "#{llama_root}/ggml/src/ggml.cpp",
    "#{llama_root}/ggml/src/ggml-alloc.c",
    "#{llama_root}/ggml/src/ggml-backend.cpp",
    "#{llama_root}/ggml/src/ggml-backend-dl.cpp",
    "#{llama_root}/ggml/src/ggml-backend-meta.cpp",
    "#{llama_root}/ggml/src/ggml-backend-reg.cpp",
    "#{llama_root}/ggml/src/ggml-opt.cpp",
    "#{llama_root}/ggml/src/ggml-quants.c",
    "#{llama_root}/ggml/src/ggml-threading.cpp",
    "#{llama_root}/ggml/src/gguf.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/binary-ops.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/ggml-cpu.c",
    "#{llama_root}/ggml/src/ggml-cpu/ggml-cpu.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/hbm.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/ops.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/quants.c",
    "#{llama_root}/ggml/src/ggml-cpu/repack.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/traits.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/unary-ops.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/vec.cpp",
    "#{llama_root}/ggml/src/ggml-cpu/arch/arm/quants.c",
    "#{llama_root}/ggml/src/ggml-cpu/arch/arm/repack.cpp",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-common.cpp",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-context.m",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-device.cpp",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-device.m",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-ops.cpp",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-tuning.cpp",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal.cpp"
  ]

  s.public_header_files = 'Classes/QwenRuntimePlugin.h'
  s.requires_arc = ['Classes/*.mm']
  s.resources = [
    "#{llama_root}/ggml/src/ggml-common.h",
    "#{llama_root}/ggml/src/ggml-metal/ggml-metal-impl.h",
    'Generated/default.metallib',
    'Generated/default-tensor.metallib',
    'Generated/kernels/*.metal.txt',
  ]
  s.resource_bundles = { 'qwen_runtime_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.platform = :ios, '18.0'
  s.frameworks = 'Foundation', 'UIKit', 'Accelerate', 'Metal', 'MetalKit', 'CoreFoundation', 'CoreGraphics', 'ImageIO', 'AudioToolbox', 'AVFoundation', 'Security', 'UniformTypeIdentifiers'
  s.libraries = 'c++', 'z', 'resolv'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => [
      '$(inherited)',
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/include\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/common\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/vendor\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/vendor/nlohmann\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/vendor/sheredom\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/vendor/hash\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/vendor/stb\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/vendor/miniaudio\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/src\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/tools/mtmd\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/ggml/include\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/ggml/src\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/ggml/src/ggml-cpu\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama_root}/ggml/src/ggml-metal\""
    ].join(' '),
    'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) GGML_SCHED_MAX_COPIES=4 GGML_USE_CPU GGML_USE_METAL _DARWIN_C_SOURCE LLAMA_VERSION=\"0.2.0\" GGML_VERSION=\"0.21.0\" GGML_COMMIT=\"5d80cff-qwen-ios\"',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks @loader_path/Frameworks',
    'MTL_HEADER_SEARCH_PATHS' => "\"${PODS_TARGET_SRCROOT}/#{llama_root}/ggml/src\" \"${PODS_TARGET_SRCROOT}/#{llama_root}/ggml/src/ggml-metal\"",
    'OTHER_CFLAGS' => '$(inherited) -Wno-shorten-64-to-32 -Wno-comma -Wno-unused-function',
    'OTHER_CPLUSPLUSFLAGS' => '$(inherited) -Wno-shorten-64-to-32 -Wno-comma -Wno-unused-function'
  }

end
