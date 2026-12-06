// Copyright 2026 StackChan Pet Talk contributors
// SPDX-License-Identifier: Apache-2.0

#import "QwenRuntimePlugin.h"
#import "QwenRuntime.h"
#import "QwenExternalFiles.h"

#import <TargetConditionals.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <atomic>
#include <memory>

namespace {
NSString *errorCode(QwenError error) {
  switch (error) {
    case QwenErrorLoad: return @"load";
    case QwenErrorUnsupportedDevice: return @"unsupported_device";
    case QwenErrorMemory: return @"memory";
    case QwenErrorPrompt: return @"prompt";
    case QwenErrorImage: return @"image";
    case QwenErrorContextFull: return @"context_full";
    case QwenErrorDecode: return @"decode";
  }
  return @"runtime";
}

FlutterError *flutterError(NSError *error) {
  NSString *externalCode = QwenExternalFileErrorCode(error);
  return [FlutterError errorWithCode:externalCode.length
      ? externalCode : errorCode(static_cast<QwenError>(error.code))
      message:error.localizedDescription ?: @"Qwen4 returned no result."
      details:nil];
}

UIViewController *presenter() {
  UIViewController *controller = nil;
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if (scene.activationState == UISceneActivationStateForegroundActive &&
        [scene isKindOfClass:UIWindowScene.class]) {
      controller = ((UIWindowScene *)scene).keyWindow.rootViewController;
      if (controller) break;
    }
  }
  if (!controller) controller = UIApplication.sharedApplication.delegate.window.rootViewController;
  while (controller.presentedViewController) controller = controller.presentedViewController;
  return controller;
}
}  // namespace

@interface QwenRuntimePlugin () <UIDocumentPickerDelegate>
@end

@implementation QwenRuntimePlugin {
  FlutterMethodChannel *_channel;
  dispatch_queue_t _queue;
  NSOperationQueue *_coordinatedQueue;
  NSFileCoordinator *_coordinator;
  QwenRuntime *_runtime;
  FlutterResult _pickerResult;
  BOOL _pickProjector;
  // Access the job pointer only on the platform thread. The worker reads its atomic flag.
  std::shared_ptr<std::atomic_bool> _job;
}

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  auto instance = [[QwenRuntimePlugin alloc] init];
  instance->_channel = [FlutterMethodChannel methodChannelWithName:@"qwen_runtime"
                                                  binaryMessenger:registrar.messenger];
  [registrar addMethodCallDelegate:instance channel:instance->_channel];
}

- (instancetype)init {
  if ((self = [super init])) {
    _queue = dispatch_queue_create("io.github.corvelis.qwen.worker", DISPATCH_QUEUE_SERIAL);
    _coordinatedQueue = [NSOperationQueue new];
    _coordinatedQueue.maxConcurrentOperationCount = 1;
    _coordinatedQueue.underlyingQueue = _queue;
    _runtime = [[QwenRuntime alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(releaseIfIdle:)
        name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(releaseIfIdle:)
        name:UIApplicationDidEnterBackgroundNotification object:nil];
  }
  return self;
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)releaseIfIdle:(NSNotification *)notification {
  if (!_job) dispatch_async(_queue, ^{ [self->_runtime releaseModel]; });
}

- (void)deviceInfo:(NSDictionary *)args result:(FlutterResult)result {
  const uint64_t ram = NSProcessInfo.processInfo.physicalMemory;
  const BOOL supported = !TARGET_OS_SIMULATOR && ram >= 11ULL * 1024 * 1024 * 1024;
  NSMutableDictionary *info = [@{@"supported": @(supported), @"ram": @(ram)} mutableCopy];
  NSString *directory = [args[@"directory"] isKindOfClass:NSString.class] ? args[@"directory"] : nil;
  if (directory.length > 0) {
    NSURL *url = [NSURL fileURLWithPath:directory isDirectory:YES];
    NSError *error = nil;
    NSNumber *excluded = nil;
    if (![url getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:&error] ||
        (!excluded.boolValue && ![url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&error])) {
      result([FlutterError errorWithCode:@"storage" message:@"Could not set up local model storage."
                                 details:error.localizedDescription]);
      return;
    }
    NSNumber *bytes = nil;
    if (![url getResourceValue:&bytes forKey:NSURLVolumeAvailableCapacityForImportantUsageKey error:nullptr] || bytes == nil) {
      [url getResourceValue:&bytes forKey:NSURLVolumeAvailableCapacityKey error:nullptr];
    }
    if (bytes != nil) info[@"availableBytes"] = bytes;
  }
  result(info);
}

- (void)pickGGUF:(BOOL)projector result:(FlutterResult)result {
  UIViewController *controller = presenter();
  if (_pickerResult || !controller.viewIfLoaded.window || controller.isBeingDismissed) {
    result([FlutterError errorWithCode:@"gguf_picker" message:@"Could not open Files." details:nil]);
    return;
  }
  // Some file providers report GGUF as generic data. Validate the format after selection.
  UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
      initForOpeningContentTypes:@[UTTypeData] asCopy:NO];
  _pickerResult = [result copy];
  _pickProjector = projector;
  picker.delegate = self;
  picker.allowsMultipleSelection = !projector;
  [controller presentViewController:picker animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
  FlutterResult result = _pickerResult;
  _pickerResult = nil;
  if (result) result(nil);
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
  FlutterResult result = _pickerResult;
  const BOOL projector = _pickProjector;
  if (!result) return;
  dispatch_async(_queue, ^{
    @autoreleasepool {
      NSError *error = nil;
      NSArray *bookmarks = QwenBookmarkGGUF(urls, projector, &error);
      dispatch_async(dispatch_get_main_queue(), ^{
        self->_pickerResult = nil;
        result(bookmarks ?: flutterError(error));
      });
    }
  });
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
  NSDictionary *args = [call.arguments isKindOfClass:NSDictionary.class] ? call.arguments : @{};
  if ([call.method isEqualToString:@"deviceInfo"]) {
    [self deviceInfo:args result:result];
    return;
  }
  if ([call.method isEqualToString:@"pickGGUF"]) {
    [self pickGGUF:[args[@"projector"] boolValue] result:result];
    return;
  }
  if ([call.method isEqualToString:@"cancel"]) {
    if (_job) {
      _job->store(true);
      dispatch_async(_queue, ^{ [self->_coordinator cancel]; });
    }
    result(nil);
    return;
  }
  if ([call.method isEqualToString:@"release"]) {
    if (_job) _job->store(true);
    dispatch_async(_queue, ^{
      [self->_coordinator cancel];
      [self->_runtime releaseModel];
      dispatch_async(dispatch_get_main_queue(), ^{ result(nil); });
    });
    return;
  }
  const BOOL generate = [call.method isEqualToString:@"generate"];
  if (!generate && ![call.method isEqualToString:@"prepare"]) {
    result(FlutterMethodNotImplemented);
    return;
  }
  if (_job) {
    result([FlutterError errorWithCode:@"busy" message:@"Qwen4 is already working." details:nil]);
    return;
  }

  auto job = std::make_shared<std::atomic_bool>(false);
  _job = job;
  dispatch_async(_queue, ^{
    self->_coordinator = QwenCoordinateExternalFiles(args, self->_coordinatedQueue,
        ^(NSDictionary *request, NSError *accessError) {
      @autoreleasepool {
        self->_coordinator = nil;
        NSError *error = accessError;
        QwenShouldContinue shouldContinue = ^BOOL{ return !job->load(); };
        NSMutableDictionary *response = nil;
        if (request && shouldContinue()) {
          if (generate) {
            NSNumber *requestId = request[@"requestId"] ?: @0;
            auto text = [NSMutableString string];
            response = [[self->_runtime generate:request shouldContinue:shouldContinue onToken:^(NSString *token) {
              [text appendString:token];
              dispatch_async(dispatch_get_main_queue(), ^{
                if (!job->load()) [self->_channel invokeMethod:@"token"
                   arguments:@{@"requestId": requestId, @"text": token}];
              });
            } error:&error] mutableCopy];
            response[@"text"] = text;
          } else if ([self->_runtime prepare:request shouldContinue:shouldContinue error:&error]) {
            response = [NSMutableDictionary dictionary];
          }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
          if (self->_job == job) self->_job.reset();
          if (job->load()) {
            result([FlutterError errorWithCode:@"cancelled" message:@"Stopped." details:nil]);
          } else if (response) {
            result(generate ? response : nil);
          } else {
            result(flutterError(error));
          }
        });
      }
    });
  });
}
@end
