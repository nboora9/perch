// Perch's system-wide Now Playing reader.
//
// Since macOS 15.4 the MediaRemote framework only answers entitled Apple binaries.
// /usr/bin/perl is one of them, so Perch runs it with perch-nowplaying.pl, which loads
// this library and calls perch_stream(). The technique comes from ungive's
// mediaremote-adapter (BSD-3-Clause, https://github.com/ungive/mediaremote-adapter);
// this is a small independent implementation of the same idea.
//
// stdout: one JSON object per line whenever what's playing changes.
// stdin:  one command per line — play, pause, toggle, next, previous, seek <seconds>.

#import <Foundation/Foundation.h>
#include <dlfcn.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*IsPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef NSString *(*ClientStringFn)(id);
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*SendCommandFn)(int, NSDictionary *);
typedef void (*SetElapsedFn)(double);

static void *mr;
static GetInfoFn getInfo;
static IsPlayingFn isPlaying;
static GetClientFn getClient;
static ClientStringFn clientBundle, clientParent;
static SendCommandFn sendCommand;
static SetElapsedFn setElapsed;
static NSString *lastArtworkKey = @"";
static dispatch_block_t pending;

static id clean(id value) {
    if (!value || value == [NSNull null]) return nil;
    if ([value isKindOfClass:[NSDate class]]) return @([(NSDate *)value timeIntervalSince1970]);
    if ([value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]]) return value;
    return nil;
}

static void emit(void) {
    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        isPlaying(dispatch_get_main_queue(), ^(BOOL playing) {
            void (^finish)(NSString *, NSString *) = ^(NSString *bundle, NSString *parent) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                out[@"playing"] = @(playing);
                if (bundle) out[@"bundle"] = bundle;
                if (parent) out[@"parent"] = parent;
                NSDictionary *keys = @{
                    @"title": @"kMRMediaRemoteNowPlayingInfoTitle",
                    @"artist": @"kMRMediaRemoteNowPlayingInfoArtist",
                    @"album": @"kMRMediaRemoteNowPlayingInfoAlbum",
                    @"duration": @"kMRMediaRemoteNowPlayingInfoDuration",
                    @"elapsed": @"kMRMediaRemoteNowPlayingInfoElapsedTime",
                    @"rate": @"kMRMediaRemoteNowPlayingInfoPlaybackRate",
                    @"timestamp": @"kMRMediaRemoteNowPlayingInfoTimestamp",
                    @"mediaType": @"kMRMediaRemoteNowPlayingInfoMediaType",
                };
                for (NSString *k in keys) {
                    id v = clean(info[keys[k]]);
                    if (v) out[k] = v;
                }
                // Artwork only when it changes: it's the bulk of each message.
                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                NSString *artKey = [NSString stringWithFormat:@"%@|%@|%lu", out[@"title"], out[@"album"], (unsigned long)art.length];
                if (art.length && ![artKey isEqualToString:lastArtworkKey]) {
                    out[@"artwork"] = [art base64EncodedStringWithOptions:0];
                }
                if (!art.length) out[@"noArtwork"] = @YES;
                lastArtworkKey = artKey;
                NSData *json = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
                if (json) {
                    fwrite(json.bytes, 1, json.length, stdout);
                    fputc('\n', stdout);
                    fflush(stdout);
                }
            };
            if (getClient && clientBundle) {
                getClient(dispatch_get_main_queue(), ^(id client) {
                    finish(client ? clientBundle(client) : nil, (client && clientParent) ? clientParent(client) : nil);
                });
            } else {
                finish(nil, nil);
            }
        });
    });
}

/// Coalesces bursts of notifications (a track change sends several) into one message.
static void schedule(void) {
    if (pending) dispatch_block_cancel(pending);
    pending = dispatch_block_create(0, ^{ emit(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), pending);
}

static void readCommands(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        char line[256];
        while (fgets(line, sizeof line, stdin)) {
            NSString *cmd = [[NSString stringWithUTF8String:line] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([cmd isEqualToString:@"play"]) sendCommand(0, nil);
                else if ([cmd isEqualToString:@"pause"]) sendCommand(1, nil);
                else if ([cmd isEqualToString:@"toggle"]) sendCommand(2, nil);
                else if ([cmd isEqualToString:@"next"]) sendCommand(4, nil);
                else if ([cmd isEqualToString:@"previous"]) sendCommand(5, nil);
                else if ([cmd hasPrefix:@"seek "] && setElapsed) setElapsed([[cmd substringFromIndex:5] doubleValue]);
                else if ([cmd isEqualToString:@"refresh"]) { lastArtworkKey = @""; emit(); }
            });
        }
        exit(0);   // Perch went away: so do we.
    });
}

void perch_stream(void *interpreter, void *cv) {
    mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!mr) { fprintf(stderr, "MediaRemote unavailable\n"); exit(2); }
    getInfo = dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
    isPlaying = dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    getClient = dlsym(mr, "MRMediaRemoteGetNowPlayingClient");
    clientBundle = dlsym(mr, "MRNowPlayingClientGetBundleIdentifier");
    clientParent = dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier");
    sendCommand = dlsym(mr, "MRMediaRemoteSendCommand");
    setElapsed = dlsym(mr, "MRMediaRemoteSetElapsedTime");
    RegisterFn reg = dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (!getInfo || !isPlaying || !sendCommand || !reg) { fprintf(stderr, "MediaRemote symbols missing\n"); exit(3); }

    reg(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationClientStateDidChange"]) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil
                                                      usingBlock:^(NSNotification *n) { schedule(); }];
    }
    readCommands();
    emit();
    CFRunLoopRun();
}
