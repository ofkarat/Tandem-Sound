// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

#import <AppKit/AppKit.h>
#import <sys/stat.h>

/// Shows the chosen icon in the Dock while Tandem Sound is closed. The Dock loads this plug-in by itself.
@interface TandemSoundDockTile : NSObject <NSDockTilePlugIn>
@end

@implementation TandemSoundDockTile {
    NSDockTile *_tile;
    id _observer;
    NSString *_path;
    struct stat _file;
}

- (instancetype)init {
    if ((self = [super init])) {
        _path = [NSBundle bundleForClass:self.class].executablePath;
        if (_path) stat(_path.fileSystemRepresentation, &_file);
    }
    return self;
}

/// After an update another file lies in the place of this one.
- (BOOL)isOutdated {
    struct stat now;
    return _file.st_ino && !stat(_path.fileSystemRepresentation, &now) && (now.st_ino != _file.st_ino || now.st_mtimespec.tv_sec != _file.st_mtimespec.tv_sec);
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
        // The Dock keeps a plug-in for weeks, also when the app has been updated long ago. When this one leaves, the Dock takes the new one at once.
        if (weakSelf.isOutdated) exit(0);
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
