#import <Foundation/Foundation.h>

@interface StroomNodeMobileRunner : NSObject
+ (BOOL)startWithScriptPath:(NSString *)scriptPath
                       host:(NSString *)host
                       port:(NSInteger)port
                      token:(NSString *)token
                 completion:(void (^)(BOOL started, NSString * _Nullable error))completion;
@end
