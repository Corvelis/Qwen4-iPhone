// Copyright 2026 StackChan Pet Talk contributors
// SPDX-License-Identifier: Apache-2.0

#import "QwenExternalFiles.h"

#include "gguf.h"
#include <cstring>
#include <memory>
#include <sys/stat.h>
#include <vector>

namespace {
NSString * const FileErrorDomain = @"qwen_external_files";
enum FileError { Access = 1, Model, Split, Projector };

NSError *fileError(FileError code, NSString *message) {
  return [NSError errorWithDomain:FileErrorDomain code:code
                         userInfo:@{NSLocalizedDescriptionKey: message}];
}

NSError *accessError() {
  return fileError(Access, @"Could not read the selected file. Select it again in Models.");
}

class ScopedURL {
public:
  explicit ScopedURL(NSURL *url) : url(url), scoped([url startAccessingSecurityScopedResource]) {}
  ScopedURL(const ScopedURL &) = delete;
  ScopedURL &operator=(const ScopedURL &) = delete;
  ~ScopedURL() {
    if (scoped) [url stopAccessingSecurityScopedResource];
  }
  NSURL * const url;

private:
  const BOOL scoped;
};

NSString *fileVersion(NSURL *url) {
  struct stat info = {};
  const char *path = url.fileSystemRepresentation;
  if (!path || stat(path, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0) return nil;
  return [NSString stringWithFormat:@"%llu:%llu:%lld:%lld:%ld",
      (unsigned long long)info.st_dev, (unsigned long long)info.st_ino,
      (long long)info.st_size, (long long)info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec];
}

const char *stringKey(const gguf_context *ctx, const char *key) {
  const auto id = gguf_find_key(ctx, key);
  return id >= 0 && gguf_get_kv_type(ctx, id) == GGUF_TYPE_STRING ? gguf_get_val_str(ctx, id) : "";
}

int splitKey(const gguf_context *ctx, const char *key, int fallback) {
  const auto id = gguf_find_key(ctx, key);
  if (id < 0) return fallback;
  return gguf_get_kv_type(ctx, id) == GGUF_TYPE_UINT16 ? gguf_get_val_u16(ctx, id) : -1;
}

NSURL *resolveBookmark(id value) {
  if (![value isKindOfClass:NSString.class]) return nil;
  NSData *data = [[NSData alloc] initWithBase64EncodedString:value options:0];
  if (!data.length) return nil;
  BOOL stale = NO;
  NSURL *url = [NSURL URLByResolvingBookmarkData:data
                                      options:NSURLBookmarkResolutionWithoutUI |
                                              NSURLBookmarkResolutionWithoutImplicitStartAccessing
                                relativeToURL:nil bookmarkDataIsStale:&stale error:nullptr];
  return url.isFileURL ? url : nil;
}
}  // namespace

NSArray<NSDictionary<NSString *, NSString *> *> *QwenBookmarkGGUF(
    NSArray<NSURL *> *urls, BOOL projector, NSError **error) {
  if (urls.count == 0 || (projector && urls.count != 1)) {
    *error = projector
        ? fileError(Projector, @"Choose one matching vision GGUF.")
        : fileError(Split, @"Select every GGUF shard of one model together.");
    return nil;
  }
  NSMutableDictionary<NSNumber *, NSDictionary<NSString *, NSString *> *> *bySplit = [NSMutableDictionary dictionary];
  for (NSURL *url in urls) {
    if (!url.isFileURL || ![url.pathExtension.lowercaseString isEqualToString:@"gguf"]) {
      *error = fileError(projector ? Projector : Model, @"Choose a GGUF file.");
      return nil;
    }
    const ScopedURL scope(url);
    NSFileCoordinator *coordinator = [NSFileCoordinator new];
    NSError *coordinationError = nil;
    __block NSError *fileFailure = nil;
    [coordinator coordinateReadingItemAtURL:scope.url options:NSFileCoordinatorReadingWithoutChanges
                                      error:&coordinationError byAccessor:^(NSURL *document) {
      if (!fileVersion(document)) {
        fileFailure = accessError();
        return;
      }
      const gguf_init_params params = {.no_alloc = true, .ctx = nullptr};
      const std::unique_ptr<gguf_context, decltype(&gguf_free)> metadata(
          gguf_init_from_file(document.fileSystemRepresentation, params), gguf_free);
      if (!metadata) {
        fileFailure = fileError(projector ? Projector : Model, @"Could not read the GGUF header.");
        return;
      }
      const int part = splitKey(metadata.get(), "split.no", 0);
      const int count = splitKey(metadata.get(), "split.count", 1);
      const auto arch = stringKey(metadata.get(), "general.architecture");
      NSNumber *key = @(part);
      if (projector) {
        const auto vision = gguf_find_key(metadata.get(), "clip.has_vision_encoder");
        if (strcmp(arch, "clip") != 0 || part != 0 || count != 1 ||
            (vision >= 0 && (gguf_get_kv_type(metadata.get(), vision) != GGUF_TYPE_BOOL ||
                            !gguf_get_val_bool(metadata.get(), vision)))) {
          fileFailure = fileError(Projector, @"Choose a matching vision GGUF (mmproj).");
          return;
        }
      } else if (count < 1 || static_cast<NSUInteger>(count) != urls.count ||
                 part < 0 || part >= count || bySplit[key] ||
                 (count > 1 && gguf_find_key(metadata.get(), "split.no") < 0)) {
        fileFailure = fileError(Split, @"Select every GGUF shard of one model together.");
        return;
      } else if ((part == 0 || *arch) && strcmp(arch, "qwen4exp") != 0) {
        fileFailure = fileError(Model, @"Choose a compatible Qwen4 GGUF.");
        return;
      }
      NSData *bookmark = [document bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
                               includingResourceValuesForKeys:nil relativeToURL:nil error:nullptr];
      if (!bookmark.length) {
        fileFailure = accessError();
        return;
      }
      bySplit[key] = @{
        @"name": document.lastPathComponent,
        @"bookmark": [bookmark base64EncodedStringWithOptions:0],
      };
    }];
    if (coordinationError || fileFailure) {
      *error = fileFailure ?: accessError();
      return nil;
    }
  }
  NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:urls.count];
  for (NSUInteger i = 0; i < urls.count; i++) {
    if (!bySplit[@(i)]) {
      *error = accessError();
      return nil;
    }
    [ordered addObject:bySplit[@(i)]];
  }
  return ordered;
}

NSFileCoordinator *QwenCoordinateExternalFiles(
    NSDictionary *request, NSOperationQueue *queue, QwenCoordinatedRequest accessor) {
  NSArray *model = request[@"modelBookmarks"];
  id vision = request[@"projectorBookmark"];
  if (!model && !vision) {
    accessor(request, nil);
    return nil;
  }
  if (model && (![model isKindOfClass:NSArray.class] || !model.count)) {
    accessor(nil, accessError());
    return nil;
  }
  const NSUInteger modelCount = model.count;
  NSMutableArray *bookmarks = [NSMutableArray arrayWithArray:model ?: @[]];
  if (vision) [bookmarks addObject:vision];

  auto scopes = std::make_shared<std::vector<std::unique_ptr<ScopedURL>>>();
  NSMutableArray<NSFileAccessIntent *> *intents = [NSMutableArray arrayWithCapacity:bookmarks.count];
  for (id bookmark in bookmarks) {
    NSURL *url = resolveBookmark(bookmark);
    if (!url) {
      accessor(nil, accessError());
      return nil;
    }
    scopes->push_back(std::make_unique<ScopedURL>(url));
    [intents addObject:[NSFileAccessIntent readingIntentWithURL:url options:NSFileCoordinatorReadingWithoutChanges]];
  }

  NSFileCoordinator *coordinator = [NSFileCoordinator new];
  [coordinator coordinateAccessWithIntents:intents queue:queue byAccessor:^(NSError *error) {
    @autoreleasepool {
      if (error) {
        accessor(nil, accessError());
        return;
      }
      NSMutableDictionary *resolved = [request mutableCopy];
      NSMutableArray *paths = [NSMutableArray arrayWithCapacity:modelCount];
      NSMutableArray *versions = [NSMutableArray arrayWithCapacity:modelCount];
      for (NSUInteger i = 0; i < scopes->size(); i++) {
        NSURL *url = intents[i].URL;
        NSString *version = fileVersion(url);
        if (!version) {
          accessor(nil, accessError());
          return;
        }
        if (i < modelCount) {
          [paths addObject:url.path];
          [versions addObject:version];
        } else {
          resolved[@"projector"] = url.path;
          resolved[@"projectorVersion"] = version;
        }
      }
      if (modelCount) {
        resolved[@"model"] = paths;
        // Invalidate a cached mmap and its prefix if an external file was replaced.
        resolved[@"modelVersion"] = [versions componentsJoinedByString:@"|"];
      }
      accessor(resolved, nil);
    }
  }];
  return coordinator;
}

NSString *QwenExternalFileErrorCode(NSError *error) {
  if (![error.domain isEqualToString:FileErrorDomain]) return @"";
  switch (error.code) {
    case Model: return @"gguf_model";
    case Split: return @"gguf_splits";
    case Projector: return @"gguf_projector";
    default: return @"gguf_access";
  }
}
