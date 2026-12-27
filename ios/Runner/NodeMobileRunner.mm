#import "NodeMobileRunner.h"
#import <dlfcn.h>
#include <cstdlib>
#include <cstring>

typedef int (*StroomNodeStart)(int argc, char *argv[]);

static NSLock *stroomNodeLock;
static BOOL stroomNodeStarted = NO;
static BOOL stroomNodeStarting = NO;
static void *stroomNodeHandle = NULL;

@implementation StroomNodeMobileRunner

+ (BOOL)startWithScriptPath:(NSString *)scriptPath
                       host:(NSString *)host
                       port:(NSInteger)port
                      token:(NSString *)token
                 completion:(void (^)(BOOL, NSString *))completion {
  NSString *support = NSHomeDirectory();
  NSString *resolvedScript = [scriptPath stringByStandardizingPath];
  if (![resolvedScript hasPrefix:[support stringByAppendingString:@"/"]] ||
      ![host isEqualToString:@"127.0.0.1"] || port < 1 || port > 65535 || token.length == 0) {
    completion(NO, @"Invalid Node broker arguments.");
    return YES;
  }
  NSString *framework = [NSBundle.mainBundle.privateFrameworksPath
      stringByAppendingPathComponent:@"NodeMobile.framework/NodeMobile"];
  if (![[NSFileManager defaultManager] fileExistsAtPath:framework]) {
    completion(NO, @"Node Mobile framework is not staged in this app.");
    return YES;
  }

  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{ stroomNodeLock = [[NSLock alloc] init]; });
  [stroomNodeLock lock];
  if (stroomNodeStarted || stroomNodeStarting) {
    [stroomNodeLock unlock];
    completion(NO, @"Node Mobile engine has already been started.");
    return YES;
  }
  stroomNodeStarting = YES;
  [stroomNodeLock unlock];

  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    NSString *shutdownFlag = [NSString stringWithFormat:@"%@.%@.shutdown", resolvedScript, token];
    if ([[NSFileManager defaultManager] fileExistsAtPath:shutdownFlag]) {
      [[NSFileManager defaultManager] removeItemAtPath:shutdownFlag error:nil];
      [[NSFileManager defaultManager] removeItemAtPath:resolvedScript error:nil];
      [stroomNodeLock lock];
      stroomNodeStarting = NO;
      [stroomNodeLock unlock];
      dispatch_async(dispatch_get_main_queue(), ^{
        completion(NO, @"Node Mobile launch was cancelled before startup.");
      });
      return;
    }
    if (stroomNodeHandle == NULL) {
      stroomNodeHandle = dlopen(framework.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    }
    StroomNodeStart nodeStart = stroomNodeHandle == NULL
        ? NULL : (StroomNodeStart)dlsym(stroomNodeHandle, "node_start");
    if (nodeStart == NULL) {
      NSString *message = [NSString stringWithFormat:@"Unable to load Node Mobile entry point: %s",
          dlerror() ?: "unknown loader error"];
      [stroomNodeLock lock];
      stroomNodeStarting = NO;
      [stroomNodeLock unlock];
      dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, message); });
      return;
    }
    if ([[NSFileManager defaultManager] fileExistsAtPath:shutdownFlag]) {
      [[NSFileManager defaultManager] removeItemAtPath:shutdownFlag error:nil];
      [[NSFileManager defaultManager] removeItemAtPath:resolvedScript error:nil];
      [stroomNodeLock lock];
      stroomNodeStarting = NO;
      [stroomNodeLock unlock];
      dispatch_async(dispatch_get_main_queue(), ^{
        completion(NO, @"Node Mobile launch was cancelled before startup.");
      });
      return;
    }
    [stroomNodeLock lock];
    if (stroomNodeStarted) {
      stroomNodeStarting = NO;
      [stroomNodeLock unlock];
      dispatch_async(dispatch_get_main_queue(), ^{
        completion(NO, @"Node Mobile engine has already been started.");
      });
      return;
    }
    stroomNodeStarting = NO;
    stroomNodeStarted = YES;
    [stroomNodeLock unlock];
    dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
    {
      NSArray<NSString *> *arguments = @[@"node", resolvedScript, host,
          [NSString stringWithFormat:@"%ld", (long)port], token];
      int argc = (int)arguments.count;
      size_t totalBytes = 0;
      for (NSString *argument in arguments) {
        totalBytes += strlen(argument.UTF8String) + 1;
      }
      char *argumentBuffer = (char *)calloc(totalBytes, sizeof(char));
      char **argv = (char **)calloc((size_t)argc, sizeof(char *));
      char *position = argumentBuffer;
      for (int i = 0; i < argc; i++) {
        const char *argument = arguments[i].UTF8String;
        size_t length = strlen(argument);
        memcpy(position, argument, length);
        position[length] = '\0';
        argv[i] = position;
        position += length + 1;
      }
      nodeStart(argc, argv);
      free(argv);
      free(argumentBuffer);
    }
  });
  return YES;
}

@end
