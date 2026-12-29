// include/MonitorPanel.h — private MonitorPanel.framework interfaces.
// Loaded via dlopen + NSClassFromString at runtime; never linked.
//
// Do not add selectors that are not verified to exist; void-returning
// undeclared selectors crash through perform().
//
// Instances are messaged through these protocols via unsafeBitCast, which is
// only valid because they are @objc protocols (single refcounted pointer
// layout). Never restate them as native Swift protocols.
#ifndef CANDELA_MONITORPANEL_H
#define CANDELA_MONITORPANEL_H
#ifdef __OBJC__
#import <Foundation/Foundation.h>

@protocol MPRefreshMode <NSObject>
@property(readonly) int modeNumber, width, height, pixelsWide, pixelsHigh, fixPtRefreshRate;
@property(readonly) BOOL isVRR;
@end

@protocol MPDisplay <NSObject>
- (id _Nullable)modeWithNumber:(int)number NS_SWIFT_NAME(mode(number:));
@property(readonly) unsigned int displayID;
@property(readonly) BOOL hasHDRModes;
@property BOOL preferHDRModes;
@end

@protocol MPDisplayMgr <NSObject>
- (NSArray * _Null_unspecified)displays;
- (BOOL)tryLockAccess;
- (void)unlockAccess;
@end

#endif /* __OBJC__ */
#endif
