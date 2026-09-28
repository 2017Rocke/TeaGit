#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// The input and output use document coordinates; AppKit owns zoom and pan.
FOUNDATION_EXPORT NSDictionary * _Nullable TGOGDFCoordinates(NSArray<NSDictionary *> *nodes,
    NSArray<NSDictionary *> *edges, double minimumWidth, NSString * _Nullable * _Nullable failure);
NS_ASSUME_NONNULL_END
