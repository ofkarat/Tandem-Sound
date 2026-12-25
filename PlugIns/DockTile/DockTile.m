// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

#import <AppKit/AppKit.h>

/// Shows the chosen icon in the Dock while Tandem Sound is closed. The Dock loads this plug-in by itself.
@interface TandemSoundDockTile : NSObject <NSDockTilePlugIn>
@end

@implementation TandemSoundDockTile {
    NSDockTile *_tile;
    id _observer;
}

- (void)setDockTile:(NSDockTile *)tile {
    NSDistributedNotificationCenter *center = NSDistributedNotificationCenter.defaultCenter;
    if (_observer) [center removeObserver:_observer];
    _observer = nil;
    _tile = tile;
    if (!tile) return;
    [self show];
    __weak TandemSoundDockTile *weakSelf = self;
    _observer = [center addObserverForName:@"com.ofkarat.tandemsound.icon" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        [weakSelf show];
    }];
}

- (void)show {
    CFStringRef app = CFSTR("com.ofkarat.tandemsound");
    CFPreferencesAppSynchronize(app);
    id choice = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("icon"), app));
    NSDictionary *files = @{@"paper": @"Paper", @"graphite": @"Graphite", @"cinema": @"Cinema", @"vinyl": @"Vinyl"};
    NSString *file = [choice isKindOfClass:NSString.class] ? files[choice] : nil;
    NSImage *image = nil;
    if (file) {
        // Contents/PlugIns/<this plug-in> → Contents/Resources/Icons
        NSURL *contents = [NSBundle bundleForClass:self.class].bundleURL.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
        NSURL *url = [contents URLByAppendingPathComponent:[NSString stringWithFormat:@"Resources/Icons/%@.png", file]];
        image = [[NSImage alloc] initWithContentsOfURL:url];
    }
    if (image) {
        NSImageView *view = [NSImageView imageViewWithImage:image];
        view.imageScaling = NSImageScaleProportionallyUpOrDown;
        _tile.contentView = view;
    } else {
        // The main icon of the app.
        _tile.contentView = nil;
    }
    [_tile display];
}

@end
