#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^QwenCoordinatedRequest)(NSDictionary * _Nullable request, NSError * _Nullable error);

// The caller runs this on a worker queue. Model shards are returned in GGUF split order.
NSArray<NSDictionary<NSString *, NSString *> *> * _Nullable QwenBookmarkGGUF(
    NSArray<NSURL *> *urls, BOOL projector, NSError **error);

// The accessor runs on queue for external files, with read coordination and security access held.
NSFileCoordinator * _Nullable QwenCoordinateExternalFiles(
    NSDictionary *request, NSOperationQueue *queue, QwenCoordinatedRequest accessor);

NSString *QwenExternalFileErrorCode(NSError * _Nullable error);

NS_ASSUME_NONNULL_END
