// "Uncharted Collection.app": the program Finder starts. It checks the Mac, asks for the game folder once,
// runs Contents/Resources/uncharted-macos/run.sh and reports a failed run.
//
// Native (arm64 + x86_64) rather than a shell script: a script cannot answer the "open" event of a second
// double-click, so it could not bring the running game to the front, and it has no window server connection of
// its own for the dialogs, the Dock and the Option key. The arm64 half also runs without Rosetta, so it can say
// that Rosetta is missing.
//
// Nothing is written inside the bundle: everything goes to ~/Library/Application Support/Uncharted Collection
// (BB_APP_DATA_DIR overrides it; run.sh reads the same variable).
//
// The game never outlives the launcher. On SIGTERM, SIGINT, SIGHUP and Quit (also log out and shut down) the
// launcher ends the game's process group itself. If it dies without running any code (SIGKILL, a crash), a
// second copy of this program, started with --watch in its own process group, sees it exit and does the same.
#import <Cocoa/Cocoa.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdatomic.h>
#include <sys/event.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>

extern char **environ;

static NSString *const kName = @"Uncharted Collection";

static _Atomic pid_t gameGroup;   // run.sh's process group; 0 when the game is not running
static atomic_bool ending;        // the launcher is being ended and is taking the game with it

// ESRCH only: a group of zombies that are not reaped yet answers EPERM and still counts.
static BOOL groupGone(pid_t group) {
    return killpg(group, 0) != 0 && errno == ESRCH;
}

// Ends run.sh, bb-probe and tee. bb-probe takes SIGTERM as closing the window (SDL sends a quit event) and
// saves its pipeline cache before it exits; SIGKILL is for a game that has not left after 5 seconds.
static void endGame(pid_t group) {
    if (groupGone(group)) return;
    fprintf(stderr, "launcher: ending the game (process group %d)\n", group);
    killpg(group, SIGTERM);
    for (int tenth = 1; tenth <= 50; ++tenth) {
        usleep(100000);
        if (groupGone(group)) {
            fprintf(stderr, "launcher: the game ended after %d.%d s\n", tenth / 10, tenth % 10);
            return;
        }
    }
    fprintf(stderr, "launcher: the game is still running after 5 s; killing it\n");
    killpg(group, SIGKILL);
}

// "--watch <launcher pid> <game group>": waits for the launcher to exit, however it does, then ends what is
// left of the game. After a normal run nothing is left and it exits at once.
static int watch(pid_t launcher, pid_t group) {
    if (launcher <= 1 || group <= 1) return 2;
    int queue = kqueue();
    struct kevent event;
    EV_SET(&event, launcher, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    // Registering fails if the launcher is already gone. getppid: its pid may have been reused by then.
    if (queue >= 0 && kevent(queue, &event, 1, NULL, 0, NULL) == 0 && getppid() == launcher)
        while (kevent(queue, NULL, 0, &event, 1, NULL) < 0 && errno == EINTR) {}
    else
        while (getppid() == launcher) sleep(1);
    endGame(group);
    return 0;
}

// Off the main thread: it is inside a modal dialog's run loop, or busy, when some signals arrive.
static void handleSignals(void) {
    static dispatch_source_t sources[3];
    const int signals[3] = { SIGTERM, SIGINT, SIGHUP };
    for (int i = 0; i < 3; ++i) {
        int number = signals[i];
        signal(number, SIG_IGN);
        sources[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, (uintptr_t)number, 0,
                                            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
        dispatch_source_set_event_handler(sources[i], ^{
            if (atomic_exchange(&ending, true)) return;
            fprintf(stderr, "launcher: signal %d\n", number);
            pid_t group = gameGroup;
            if (group) endGame(group);
            _exit(0);
        });
        dispatch_resume(sources[i]);
    }
}

// Without these Uncharted 1 does not start (docs/macos/GAME_FILES.md). A trailing slash marks a folder.
static NSArray<NSString *> *requiredFiles(void) {
    return @[ @"eboot.bin", @"sce_module/libc.prx", @"sce_module/libSceFios2.prx", @"sce_sys/param.sfo",
              @"shareddata/chunks.txt", @"u1data/build/main/" ];
}
// Needed only to play that game.
static NSArray<NSString *> *otherGameFiles(void) {
    return @[ @"big2-ps4_Shipping.elf", @"u2data/build/main/", @"big3-ps4_Shipping.elf", @"u3data/build/main/" ];
}

static NSArray<NSString *> *missingFrom(NSString *folder, NSArray<NSString *> *names) {
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSString *name in names) {
        BOOL isFolder = NO;
        BOOL exists = [NSFileManager.defaultManager fileExistsAtPath:[folder stringByAppendingPathComponent:name]
                                                         isDirectory:&isFolder];
        if (!exists || isFolder != [name hasSuffix:@"/"]) [missing addObject:name];
    }
    return missing;
}

// Shows a dialog and returns the index of the button pressed. The first button is the default.
static NSInteger ask(NSString *title, NSString *text, NSArray<NSString *> *buttons) {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = title;
    alert.informativeText = text;
    for (NSString *button in buttons) [alert addButtonWithTitle:button];
    [NSApp activateIgnoringOtherApps:YES];
    fprintf(stderr, "launcher: dialog \"%s\" [%s]\n%s\n", title.UTF8String,
            [buttons componentsJoinedByString:@" | "].UTF8String, text.UTF8String);
    return [alert runModal] - NSAlertFirstButtonReturn;
}

static BOOL succeeds(NSString *program, NSArray<NSString *> *arguments) {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:program];
    task.arguments = arguments;
    task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:nil]) return NO;
    [task waitUntilExit];
    return task.terminationStatus == 0;
}

// The running game: the bb-probe in process group `group`, or any bb-probe if group is 0.
static NSRunningApplication *runningGame(pid_t group) {
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if (![app.executableURL.lastPathComponent isEqualToString:@"bb-probe"]) continue;
        if (!group || getpgid(app.processIdentifier) == group) return app;
    }
    return nil;
}

// The frame of that game's window, in AppKit's screen coordinates; the main display's while it has none.
static NSRect gameFrame(pid_t group) {
    NSRect display = NSScreen.screens.firstObject.frame;   // the one with the origin, where the game's window opens
    NSRunningApplication *game = runningGame(group);
    if (!game) return display;
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in windows) {
        CGRect frame;
        if ([window[(__bridge id)kCGWindowOwnerPID] intValue] == game.processIdentifier &&
            CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds], &frame) &&
            frame.size.width > 400)
            return NSMakeRect(frame.origin.x, NSMaxY(display) - CGRectGetMaxY(frame), frame.size.width, frame.size.height);
    }
    return display;
}

static void bringToFront(NSRunningApplication *app) {
    if (@available(macOS 14.0, *)) [NSApp yieldActivationToApplication:app];
    [app activateWithOptions:NSApplicationActivateAllWindows];
}

// A small window over the still black game window while the game prepares its first frame. It never takes the
// keyboard, the mouse or the active state: the game is the active app and has the controller.
@interface WaitPanel : NSPanel
@end

@implementation WaitPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }

- (void)centerOn:(NSRect)frame {
    NSPoint origin = NSMakePoint(round(NSMidX(frame) - self.frame.size.width / 2),
                                 round(NSMidY(frame) - self.frame.size.height / 2));
    if (!NSEqualPoints(origin, self.frame.origin)) [self setFrameOrigin:origin];
}

- (instancetype)initForWait {
    self = [super initWithContentRect:NSMakeRect(0, 0, 380, 84)
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered defer:NO];
    if (!self) return nil;
    self.title = @"Preparing the game";
    self.level = NSFloatingWindowLevel;
    self.hidesOnDeactivate = NO;
    self.ignoresMouseEvents = YES;
    self.releasedWhenClosed = NO;
    self.opaque = NO;
    self.backgroundColor = NSColor.clearColor;
    // Also over a full-screen game, which has a Space of its own.
    self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                              NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;

    NSVisualEffectView *back = [[NSVisualEffectView alloc] initWithFrame:self.contentView.bounds];
    back.material = NSVisualEffectMaterialHUDWindow;
    back.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    back.state = NSVisualEffectStateActive;
    back.wantsLayer = YES;
    back.layer.cornerRadius = 12;
    self.contentView = back;

    NSProgressIndicator *spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(20, 26, 32, 32)];
    spinner.style = NSProgressIndicatorStyleSpinning;
    [spinner startAnimation:nil];
    [back addSubview:spinner];

    NSTextField *title = [NSTextField labelWithString:@"Preparing the game"];
    title.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    title.frame = NSMakeRect(68, 50, 300, 20);
    [back addSubview:title];
    NSTextField *text = [NSTextField wrappingLabelWithString:@"The first start after an install or update can take "
                                                             @"a minute. Later starts are fast."];
    text.font = [NSFont systemFontOfSize:12];
    text.textColor = NSColor.secondaryLabelColor;
    text.selectable = NO;
    text.frame = NSMakeRect(68, 14, 300, 34);
    [back addSubview:text];
    return self;
}
@end

@interface Launcher : NSObject <NSApplicationDelegate>
@property BOOL chooseAgain;   // Option was held while opening
@end

@implementation Launcher {
    NSString *_data;          // the Application Support folder
    NSString *_payload;       // Contents/Resources/uncharted-macos
    NSTimer *_watch;
    // The wait for the first frame, followed through what run.sh and the game print (launcher.log).
    NSTimer *_wait;
    NSFileHandle *_output;
    NSMutableData *_line;     // the part of the last line that has been read
    NSDate *_waitStart;       // nil: the game has presented a frame
    BOOL _firstStart;         // run.sh said that this build has not started this game yet
    WaitPanel *_panel;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    dispatch_async(dispatch_get_main_queue(), ^{ [self start]; });
}

// A second double-click while this copy is running.
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    (void)sender; (void)visible;
    pid_t group = gameGroup;
    NSRunningApplication *game = group ? runningGame(group) : nil;
    if (game) {
        fprintf(stderr, "launcher: opened again; bringing the game to the front\n");
        bringToFront(game);
        // Opening a running app puts it back in the Dock, next to the game: leave it again.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
            bringToFront(game);
        });
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
    return NO;
}

// Quit from the Dock or the menu, log out, shut down: the game goes too.
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    atomic_store(&ending, true);
    [self endWait:@"quit"];
    pid_t group = gameGroup;
    // Waits here, so that log out and shut down wait for the game too.
    if (group) endGame(group);
    return NSTerminateNow;
}

- (void)start {
    NSString *override = NSProcessInfo.processInfo.environment[@"BB_APP_DATA_DIR"];
    _data = override.length ? override
        : [NSHomeDirectory() stringByAppendingPathComponent:[@"Library/Application Support" stringByAppendingPathComponent:kName]];
    _payload = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"uncharted-macos"];
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtPath:[_data stringByAppendingPathComponent:@"user"]
                                 withIntermediateDirectories:YES attributes:nil error:&error]) {
        ask(@"The data folder cannot be created", error.localizedDescription, @[ @"Quit" ]);
        exit(1);
    }

    // One copy at a time. The descriptor is inherited by run.sh and its children, so the lock also holds if
    // this launcher is killed while the game keeps running.
    int lock = open([_data stringByAppendingPathComponent:@"running.lock"].fileSystemRepresentation, O_CREAT | O_RDWR, 0644);
    if (lock >= 0 && flock(lock, LOCK_EX | LOCK_NB) != 0 && errno == EWOULDBLOCK) {
        NSRunningApplication *game = runningGame(0);
        ask([kName stringByAppendingString:@" is already running"], @"Only one copy can run at a time.", @[ @"OK" ]);
        if (game) bringToFront(game);
        exit(0);
    }

    [self checkThisMac];
    NSString *game = [self gameFolder];
    [self run:game];
}

- (void)checkThisMac {
    NSOperatingSystemVersion minimum = { 15, 4, 0 };
    if (![NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:minimum]) {
        ask(@"This macOS version is too old",
            [NSString stringWithFormat:@"%@ needs macOS 15.4 or newer. This Mac has %@.", kName,
                                       NSProcessInfo.processInfo.operatingSystemVersionString],
            @[ @"Quit" ]);
        exit(1);
    }

    int arm64 = 0;
    size_t size = sizeof(arm64);
    if (sysctlbyname("hw.optional.arm64", &arm64, &size, NULL, 0) != 0) arm64 = 0;
    if (!arm64) {
        if (ask(@"This is an Intel Mac",
                @"This port is made for Apple Silicon Macs (M1 or newer). It has never been run on an Intel Mac: "
                @"it may not start, or may draw wrongly or very slowly.",
                @[ @"Quit", @"Try Anyway" ]) == 0)
            exit(0);
    } else if (!succeeds(@"/usr/bin/arch", @[ @"-x86_64", @"/usr/bin/true" ])) {
        NSString *command = @"softwareupdate --install-rosetta --agree-to-license";
        if (ask(@"Rosetta 2 is not installed",
                [NSString stringWithFormat:@"The game needs Apple's Rosetta 2. To install it, open Terminal, paste this "
                                           @"command, press Return, then open this app again:\n\n%@", command],
                @[ @"Copy Command and Open Terminal", @"Quit" ]) == 0) {
            [NSPasteboard.generalPasteboard clearContents];
            [NSPasteboard.generalPasteboard setString:command forType:NSPasteboardTypeString];
            [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:@"/System/Applications/Utilities/Terminal.app"]];
            // Give the request time to reach LaunchServices before this process ends.
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
        }
        exit(0);
    }

    // Without the Command Line Tools /usr/bin/python3 is a stub, so ask xcode-select first.
    if (!succeeds(@"/usr/bin/xcode-select", @[ @"-p" ]) || !succeeds(@"/usr/bin/python3", @[ @"-c", @"" ])) {
        if (ask(@"Apple's Command Line Tools are needed",
                @"The game is prepared with python3, which is part of Apple's free Command Line Tools. Click Install, "
                @"follow Apple's window, and open this app again when it has finished.",
                @[ @"Install", @"Quit" ]) == 0)
            succeeds(@"/usr/bin/xcode-select", @[ @"--install" ]);
        exit(0);
    }
}

// The saved game folder if it is still complete, otherwise one the player picks. Exits if the player gives up.
- (NSString *)gameFolder {
    NSString *record = [_data stringByAppendingPathComponent:@"game-folder.txt"];
    NSString *saved = [[NSString stringWithContentsOfFile:record encoding:NSUTF8StringEncoding error:nil]
        stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (saved.length && !self.chooseAgain) {
        NSArray<NSString *> *missing = missingFrom(saved, requiredFiles());
        if (!missing.count) return saved;
        [self reportMissing:missing in:saved];
    }

    for (;;) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseDirectories = YES;
        panel.canChooseFiles = NO;
        panel.allowsMultipleSelection = NO;
        panel.message = @"Choose your game folder: the one that contains eboot.bin.";
        panel.prompt = @"Choose";
        if (saved.length) panel.directoryURL = [NSURL fileURLWithPath:saved];
        [NSApp activateIgnoringOtherApps:YES];
        fprintf(stderr, "launcher: folder picker \"%s\"\n", panel.message.UTF8String);
        if ([panel runModal] != NSModalResponseOK) exit(0);
        NSString *folder = panel.URL.path;

        NSArray<NSString *> *missing = missingFrom(folder, requiredFiles());
        if (missing.count) {
            [self reportMissing:missing in:folder];
            continue;
        }
        NSArray<NSString *> *others = missingFrom(folder, otherGameFiles());
        if (others.count &&
            ask(@"Not all three games are there",
                [NSString stringWithFormat:@"Uncharted 1 can be played. Missing for Uncharted 2 or 3:\n\n%@",
                                           [others componentsJoinedByString:@"\n"]],
                @[ @"Use This Folder", @"Choose Another" ]) == 1)
            continue;
        NSError *error = nil;
        if (![folder writeToFile:record atomically:YES encoding:NSUTF8StringEncoding error:&error])
            ask(@"The game folder could not be saved", error.localizedDescription, @[ @"Continue" ]);
        return folder;
    }
}

// Returns when the player wants to pick again; exits otherwise.
- (void)reportMissing:(NSArray<NSString *> *)missing in:(NSString *)folder {
    if (ask(@"Game files are missing",
            [NSString stringWithFormat:@"%@\n\ndoes not contain:\n\n%@", folder, [missing componentsJoinedByString:@"\n"]],
            @[ @"Choose Folder…", @"Quit" ]) == 1)
        exit(0);
}

- (void)run:(NSString *)gameFolder {
    NSString *log = [_data stringByAppendingPathComponent:@"user/launcher.log"];
    setenv("BB_GAME_DIR", gameFolder.fileSystemRepresentation, 1);
    setenv("BB_EXE", "u1", 1);
    setenv("BB_APP_DATA_DIR", _data.fileSystemRepresentation, 1);

    posix_spawn_file_actions_t files;
    posix_spawn_file_actions_init(&files);
    posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_addopen(&files, 1, log.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    posix_spawn_file_actions_adddup2(&files, 1, 2);
    // The in-game "Apply and restart" runs "bash run.sh" in the current folder, so it must be the package.
    posix_spawn_file_actions_addchdir_np(&files, _payload.fileSystemRepresentation);

    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    sigset_t all, none;
    sigfillset(&all);
    sigemptyset(&none);
    posix_spawnattr_setsigdefault(&attributes, &all);
    posix_spawnattr_setsigmask(&attributes, &none);
    posix_spawnattr_setpgroup(&attributes, 0);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK);

    char *const arguments[] = { "bash", "run.sh", NULL };
    pid_t pid = 0;
    int failed = posix_spawn(&pid, "/bin/bash", &files, &attributes, arguments, environ);
    posix_spawn_file_actions_destroy(&files);
    posix_spawnattr_destroy(&attributes);
    if (failed) {
        ask(@"The game could not be started", @(strerror(failed)), @[ @"Quit" ]);
        exit(1);
    }
    gameGroup = pid;
    fprintf(stderr, "launcher: run.sh started (pid %d), game folder %s\n", pid, gameFolder.fileSystemRepresentation);
    [self startWatcher:pid];
    [self followOutput:log];

    // Once the game has its window: put it in front and leave the Dock to it.
    _watch = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        NSRunningApplication *game = runningGame(pid);
        if (!game || game.activationPolicy != NSApplicationActivationPolicyRegular) return;
        bringToFront(game);
        BOOL hidden = [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        fprintf(stderr, "launcher: game is up (pid %d); launcher %s the Dock\n", game.processIdentifier,
                hidden ? "left" : "could not leave");
        [timer invalidate];
    }];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        int status = 0;
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
        int code = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
        dispatch_async(dispatch_get_main_queue(), ^{ [self ended:code log:log]; });
    });
}

// Shows the panel while a game prepares its first frame: 5 s after the start if this is the first start of that game
// with this build, 15 s otherwise (a normal start takes about 7 s on an M4 Max; Metal may have lost its cache).
// Also after a switch in the collection menu and after "Apply and restart": run.sh prints the same lines again.
- (void)followOutput:(NSString *)log {
    _output = [NSFileHandle fileHandleForReadingAtPath:log];
    _line = [NSMutableData data];
    _waitStart = [NSDate date];
    _wait = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        [self readOutput];
        if (!self->_waitStart) return;
        if (self->_panel) {
            [self->_panel centerOn:gameFrame(gameGroup)];   // the game's window may have opened or moved meanwhile
            return;
        }
        NSTimeInterval waited = -self->_waitStart.timeIntervalSinceNow;
        if (waited < (self->_firstStart ? 5 : 15)) return;
        self->_panel = [[WaitPanel alloc] initForWait];
        [self->_panel centerOn:gameFrame(gameGroup)];
        [self->_panel orderFrontRegardless];
        fprintf(stderr, "launcher: panel \"%s\" after %.1f s\n", self->_panel.title.UTF8String, waited);
    }];
}

- (void)readOutput {
    NSData *more = [_output readDataToEndOfFileAndReturnError:nil];
    if (!more.length) return;
    [_line appendData:more];
    const char *start = _line.bytes, *end = start + _line.length, *newline;
    while (start < end && (newline = memchr(start, '\n', (size_t)(end - start)))) {
        size_t length = (size_t)(newline - start);
#define STARTS_WITH(text) (length >= sizeof(text) - 1 && !memcmp(start, text, sizeof(text) - 1))
        if (STARTS_WITH("GPU: first frame presented")) {
            [self endWait:@"first frame"];
        } else if (STARTS_WITH(">>> Trocando") || STARTS_WITH("Game u")) {  // a switch; run.sh starts a game
            if (!_waitStart) _waitStart = [NSDate date];
        } else if (STARTS_WITH("First start of ")) {
            _firstStart = YES;
        }
#undef STARTS_WITH
        start = newline + 1;
    }
    [_line replaceBytesInRange:NSMakeRange(0, (NSUInteger)(start - (const char *)_line.bytes)) withBytes:NULL length:0];
}

- (void)endWait:(NSString *)reason {
    if (_waitStart)
        fprintf(stderr, "launcher: %s after %.1f s%s\n", reason.UTF8String, -_waitStart.timeIntervalSinceNow,
                _panel ? "; panel closed" : "");
    _waitStart = nil;
    _firstStart = NO;
    [_panel orderOut:nil];
    _panel = nil;
}

- (void)startWatcher:(pid_t)group {
    char launcher[16], game[16];
    snprintf(launcher, sizeof(launcher), "%d", getpid());
    snprintf(game, sizeof(game), "%d", group);
    const char *program = NSBundle.mainBundle.executablePath.fileSystemRepresentation;
    char *const arguments[] = { (char *)program, "--watch", launcher, game, NULL };

    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    sigset_t all, none;
    sigfillset(&all);
    sigemptyset(&none);
    posix_spawnattr_setsigdefault(&attributes, &all);
    posix_spawnattr_setsigmask(&attributes, &none);
    posix_spawnattr_setpgroup(&attributes, 0);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK);
    pid_t pid = 0;
    int failed = posix_spawn(&pid, program, NULL, &attributes, arguments, environ);
    posix_spawnattr_destroy(&attributes);
    if (failed) fprintf(stderr, "launcher: the watcher did not start: %s\n", strerror(failed));
}

- (void)ended:(int)code log:(NSString *)log {
    // The signal handler ends the launcher once the whole group is gone; run.sh goes first.
    if (atomic_load(&ending)) return;
    gameGroup = 0;
    [_watch invalidate];
    [_wait invalidate];
    [self endWait:@"run.sh ended"];
    fprintf(stderr, "launcher: run.sh ended with exit code %d\n", code);
    // 0: the window was closed or the game quit. 130 and 143: someone interrupted or terminated it on purpose.
    if (code == 0 || code == 128 + SIGINT || code == 128 + SIGTERM) exit(0);

    // run.sh starts last_run.log only after preparing the game and does not stop if that fails, so the cause can
    // be missing there. launcher.log has everything run.sh printed: make last_run.log that complete record.
    NSString *last = [_data stringByAppendingPathComponent:@"user/last_run.log"];
    [NSFileManager.defaultManager removeItemAtPath:last error:nil];
    [NSFileManager.defaultManager copyItemAtPath:log toPath:last error:nil];
    if (ask(@"The game stopped with an error",
            [NSString stringWithFormat:@"Exit code %d. The log says what happened.\n\nTo choose another game folder, "
                                       @"hold Option while opening the app.", code],
            @[ @"Show Log", @"Quit" ]) == 0) {
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ [NSURL fileURLWithPath:last] ]];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
    }
    exit(1);
}

@end

int main(int argc, const char *argv[]) {
    if (argc == 4 && !strcmp(argv[1], "--watch")) return watch(atoi(argv[2]), atoi(argv[3]));
    handleSignals();
    @autoreleasepool {
        // Read at once: the player lets go of the key soon after opening.
        BOOL option = (NSEvent.modifierFlags & NSEventModifierFlagOption) != 0;
        NSApplication *app = NSApplication.sharedApplication;
        static Launcher *launcher;
        launcher = [[Launcher alloc] init];
        launcher.chooseAgain = option;
        app.delegate = launcher;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSMenu *bar = [[NSMenu alloc] init];
        NSMenuItem *item = [bar addItemWithTitle:@"" action:NULL keyEquivalent:@""];
        item.submenu = [[NSMenu alloc] init];
        [item.submenu addItemWithTitle:[@"Quit " stringByAppendingString:kName] action:@selector(terminate:) keyEquivalent:@"q"];
        app.mainMenu = bar;
        [app run];
    }
    return 0;
}
