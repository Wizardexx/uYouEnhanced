// NoShorts — removes YouTube Shorts from uYouEnhanced (YouTube 21.x).
// No settings toggle on purpose: the only way to get Shorts back is to remove this dylib.
//
// What it does:
//   1. Removes the Shorts tab (pivot id "FEshorts") and the Create "+" button
//      (pivot id "FEuploads") from the bottom bar.
//   2. Forces uYou/uYouEnhanced's own "hide Shorts" switches on, so Shorts shelves
//      and cells are filtered out of Home, Subscriptions and search.
//   3. Empties every Shorts data source, so the Shorts player has nothing to play,
//      and closes the Shorts player screen if it is opened anyway
//      (link, notification, channel "Shorts" tab, etc.).

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface YTIPivotBarItemRenderer : NSObject
@property (nonatomic, copy, readwrite) NSString *pivotIdentifier;
@end

@interface YTIPivotBarIconOnlyItemRenderer : NSObject
@property (nonatomic, copy, readwrite) NSString *pivotIdentifier;
@end

@interface YTIPivotBarSupportedRenderers : NSObject
- (YTIPivotBarItemRenderer *)pivotBarItemRenderer;
- (YTIPivotBarIconOnlyItemRenderer *)pivotBarIconOnlyItemRenderer;
@end

@interface YTReelWatchRootViewController : UIViewController
@end
@interface YTReelPlayerViewController : UIViewController
@end
@interface YTShortsPlayerViewController : YTReelPlayerViewController
@end
@interface YTPivotBarView : UIView
@end
@interface YTReelDataSource : NSObject
@end
@interface YTReelContentModel : NSObject
@end
@interface YTReelInfinitePlaybackDataSource : NSObject
@end

@interface YTIPivotBarRenderer : NSObject
- (NSMutableArray<YTIPivotBarSupportedRenderers *> *)itemsArray;
@end

#pragma mark - Helpers

static BOOL NOSIsShortsPivotIdentifier(NSString *identifier) {
    if (![identifier isKindOfClass:[NSString class]]) return NO;
    return [identifier hasPrefix:@"FEshorts"] || [identifier isEqualToString:@"FEuploads"];
}

static BOOL NOSIsShortsPivotItem(YTIPivotBarSupportedRenderers *item) {
    @try {
        if ([item respondsToSelector:@selector(pivotBarItemRenderer)]) {
            id r = [item pivotBarItemRenderer];
            if ([r respondsToSelector:@selector(pivotIdentifier)] && NOSIsShortsPivotIdentifier([r pivotIdentifier]))
                return YES;
        }
        if ([item respondsToSelector:@selector(pivotBarIconOnlyItemRenderer)]) {
            id r = [item pivotBarIconOnlyItemRenderer];
            if ([r respondsToSelector:@selector(pivotIdentifier)] && NOSIsShortsPivotIdentifier([r pivotIdentifier]))
                return YES;
        }
    } @catch (__unused NSException *e) {}
    return NO;
}

static void NOSRemoveShortsFromPivotRenderer(YTIPivotBarRenderer *renderer) {
    if (![renderer respondsToSelector:@selector(itemsArray)]) return;
    NSMutableArray *items = [renderer itemsArray];
    if (![items isKindOfClass:[NSMutableArray class]]) return;
    NSIndexSet *idx = [items indexesOfObjectsPassingTest:^BOOL(id obj, NSUInteger i, BOOL *stop) {
        return NOSIsShortsPivotItem(obj);
    }];
    if (idx.count) [items removeObjectsAtIndexes:idx];
}

// Close a Shorts screen: pop it from its navigation stack or dismiss it.
static void NOSCloseShortsController(UIViewController *vc) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UINavigationController *nav = vc.navigationController;
        if (nav && nav.viewControllers.count > 1) {
            NSUInteger i = [nav.viewControllers indexOfObjectIdenticalTo:vc];
            if (i != NSNotFound && i > 0) {
                [nav popToViewController:nav.viewControllers[i - 1] animated:NO];
                return;
            }
            UIViewController *p = vc.parentViewController;
            while (p && p.parentViewController != nav) p = p.parentViewController;
            if (p) {
                NSUInteger j = [nav.viewControllers indexOfObjectIdenticalTo:p];
                if (j != NSNotFound && j > 0) {
                    [nav popToViewController:nav.viewControllers[j - 1] animated:NO];
                    return;
                }
            }
        }
        UIViewController *presented = vc;
        while (presented.parentViewController) presented = presented.parentViewController;
        if (presented.presentingViewController) {
            [presented dismissViewControllerAnimated:NO completion:nil];
        }
    });
}

static void NOSSilenceShortsPlayer(UIViewController *vc) {
    @try {
        if ([vc respondsToSelector:@selector(player)]) {
            id player = [vc valueForKey:@"player"];
            if ([player respondsToSelector:@selector(pause)]) [player performSelector:@selector(pause)];
        }
        if ([vc respondsToSelector:@selector(currentVideo)]) {
            id video = [vc performSelector:@selector(currentVideo)];
            if ([video respondsToSelector:@selector(pause)]) [video performSelector:@selector(pause)];
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - 1. Bottom bar

%group gPivot
%hook YTPivotBarView
- (void)setRenderer:(YTIPivotBarRenderer *)renderer {
    NOSRemoveShortsFromPivotRenderer(renderer);
    %orig;
}
%end
%end

#pragma mark - 2. Force the built-in "hide Shorts" switches

static NSSet<NSString *> *NOSForcedOnKeys(void) {
    static NSSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSSet setWithArray:@[@"hideShortsTab", @"hideShortsCells", @"removeShortsCell", @"hideCreateTab"]];
    });
    return set;
}

static NSSet<NSString *> *NOSForcedOffKeys(void) {
    static NSSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // This switch redirects tab index 1 to Home. With the Shorts tab gone,
        // index 1 is Subscriptions, so it must stay off.
        set = [NSSet setWithArray:@[@"disableResumeToShorts_enabled"]];
    });
    return set;
}

%group gDefaults
%hook NSUserDefaults
- (BOOL)boolForKey:(NSString *)key {
    if (key && [NOSForcedOnKeys() containsObject:key]) return YES;
    if (key && [NOSForcedOffKeys() containsObject:key]) return NO;
    return %orig;
}
%end
%end

#pragma mark - 3. Shorts player: no content, and close it

%group gReelDataSource
%hook YTReelDataSource
- (id)makeContentModelForEntry:(id)entry { return nil; }
%end
%end

%group gReelContentModel
%hook YTReelContentModel
+ (id)makeContentModelForEntry:(id)entry { return nil; }
%end
%end

%group gReelInfinite
%hook YTReelInfinitePlaybackDataSource
- (id)makeContentModelForEntry:(id)entry { return nil; }
- (void)setReels:(NSMutableOrderedSet *)reels {
    if ([reels isKindOfClass:[NSMutableOrderedSet class]]) [reels removeAllObjects];
    %orig;
}
%end
%end

// Full-screen Shorts container: hide it and close it.
%group gReelWatchRoot
%hook YTReelWatchRootViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    self.view.hidden = YES;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NOSCloseShortsController(self);
}
%end
%end

// Individual Shorts players (also used for inline previews): hide and pause, never navigate.
%group gReelPlayer
%hook YTReelPlayerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    self.view.hidden = YES;
    NOSSilenceShortsPlayer(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NOSSilenceShortsPlayer(self);
}
%end
%end

%group gShortsPlayer
%hook YTShortsPlayerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    self.view.hidden = YES;
    NOSSilenceShortsPlayer(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NOSSilenceShortsPlayer(self);
}
%end
%end

%ctor {
    @autoreleasepool {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        for (NSString *k in NOSForcedOnKeys()) [d setBool:YES forKey:k];
        for (NSString *k in NOSForcedOffKeys()) [d setBool:NO forKey:k];

        %init(gDefaults);
        if (objc_getClass("YTPivotBarView")) { %init(gPivot); }
        if (objc_getClass("YTReelDataSource")) { %init(gReelDataSource); }
        if (objc_getClass("YTReelContentModel")) { %init(gReelContentModel); }
        if (objc_getClass("YTReelInfinitePlaybackDataSource")) { %init(gReelInfinite); }
        if (objc_getClass("YTReelWatchRootViewController")) { %init(gReelWatchRoot); }
        if (objc_getClass("YTReelPlayerViewController")) { %init(gReelPlayer); }
        if (objc_getClass("YTShortsPlayerViewController")) { %init(gShortsPlayer); }
    }
}
