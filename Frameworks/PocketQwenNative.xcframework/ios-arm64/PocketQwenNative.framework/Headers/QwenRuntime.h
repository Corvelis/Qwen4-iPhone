#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef BOOL (^QwenShouldContinue)(void);
typedef void (^QwenTokenHandler)(NSString *text);

typedef NS_ENUM(NSInteger, QwenError) {
  QwenErrorLoad = 1,
  QwenErrorUnsupportedDevice,
  QwenErrorMemory,
  QwenErrorPrompt,
  QwenErrorImage,
  QwenErrorContextFull,
  QwenErrorDecode,
};

@interface QwenRuntime : NSObject

// Call these methods on the same serial queue.
- (BOOL)prepare:(NSDictionary *)request
    shouldContinue:(QwenShouldContinue)shouldContinue
             error:(NSError **)error;
- (nullable NSDictionary *)generate:(NSDictionary *)request
                     shouldContinue:(QwenShouldContinue)shouldContinue
                            onToken:(QwenTokenHandler)onToken
                              error:(NSError **)error;
- (void)releaseModel;

@end

NS_ASSUME_NONNULL_END
