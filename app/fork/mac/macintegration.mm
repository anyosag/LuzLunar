#include "macintegration.h"

#include <QGuiApplication>

#include <QWindow>

#include <dlfcn.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>

#import <AppKit/AppKit.h>

namespace
{
    id s_ShortcutMonitor = nil;

    // SkyLight's symbolic hot key calls (CGError is 0 on success)
    typedef int (*SetHotKeyEnabledFn)(uint32_t id, bool enabled);
    typedef bool (*IsHotKeyEnabledFn)(uint32_t id);
    typedef int (*SetHotKeyEnabledForConnectionFn)(int connection, uint32_t id, bool enabled);
    typedef int (*MainConnectionFn)(void);
    typedef const char* (*HotKeyNameFn)(uint32_t id);

    struct HotKeyApi {
        SetHotKeyEnabledFn setEnabled;
        IsHotKeyEnabledFn isEnabled;
        SetHotKeyEnabledForConnectionFn setEnabledForConnection;
        MainConnectionFn mainConnection;
        HotKeyNameFn name;

        HotKeyApi()
        {
            setEnabled = reinterpret_cast<SetHotKeyEnabledFn>(dlsym(RTLD_DEFAULT, "CGSSetSymbolicHotKeyEnabled"));
            isEnabled = reinterpret_cast<IsHotKeyEnabledFn>(dlsym(RTLD_DEFAULT, "CGSIsSymbolicHotKeyEnabled"));
            setEnabledForConnection = reinterpret_cast<SetHotKeyEnabledForConnectionFn>(
                dlsym(RTLD_DEFAULT, "CGSSetSymbolicHotKeyEnabledForConnection"));
            mainConnection = reinterpret_cast<MainConnectionFn>(dlsym(RTLD_DEFAULT, "CGSMainConnectionID"));
            name = reinterpret_cast<HotKeyNameFn>(dlsym(RTLD_DEFAULT, "SLSSymbolicHotKeyName"));
        }

        bool available() const
        {
            return setEnabled && isEnabled && setEnabledForConnection && mainConnection && name;
        }
    };

    const HotKeyApi& hotKeyApi()
    {
        static const HotKeyApi s_Api;
        return s_Api;
    }
}

bool MacIntegration::symbolicHotKeysAvailable()
{
    return hotKeyApi().available();
}

bool MacIntegration::isSymbolicHotKeyEnabled(int id)
{
    const HotKeyApi& api = hotKeyApi();
    return api.available() && api.isEnabled(static_cast<uint32_t>(id));
}

bool MacIntegration::setSymbolicHotKeyEnabled(int id, bool enabled, bool forApp)
{
    const HotKeyApi& api = hotKeyApi();
    if (!api.available()) {
        return false;
    }

    int err = forApp ? api.setEnabledForConnection(api.mainConnection(), static_cast<uint32_t>(id), enabled)
                     : api.setEnabled(static_cast<uint32_t>(id), enabled);
    return err == 0;
}

std::string MacIntegration::symbolicHotKeyName(int id)
{
    const HotKeyApi& api = hotKeyApi();
    const char* name = api.available() ? api.name(static_cast<uint32_t>(id)) : nullptr;
    return name ? std::string(name) : std::string();
}

bool MacIntegration::screenshotOverlayVisible()
{
    // Window owners are readable without the screen recording permission (titles aren't)
    CFArrayRef windows = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
                                                    kCGNullWindowID);
    if (windows == nullptr) {
        return false;
    }

    bool visible = false;
    for (CFIndex i = 0; i < CFArrayGetCount(windows) && !visible; i++) {
        CFDictionaryRef window = static_cast<CFDictionaryRef>(CFArrayGetValueAtIndex(windows, i));
        CFStringRef owner = static_cast<CFStringRef>(CFDictionaryGetValue(window, kCGWindowOwnerName));
        visible = owner != nullptr && CFStringCompare(owner, CFSTR("screencapture"), 0) == kCFCompareEqualTo;
    }
    CFRelease(windows);
    return visible;
}

void MacIntegration::setStreamShortcutGuard(bool enabled)
{
    if (enabled && s_ShortcutMonitor == nil) {
        // Local monitors run from -[NSApplication sendEvent:]. SDL's event pump handles the key
        // before calling sendEvent:, so dropping the event here only stops AppKit's own handling,
        // such as the app menu's key equivalents.
        s_ShortcutMonitor = [[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                                                   handler:^NSEvent*(NSEvent* event) {
            if (event.modifierFlags & NSEventModifierFlagCommand) {
                return nil;
            }
            return event;
        }] retain];
    }
    else if (!enabled && s_ShortcutMonitor != nil) {
        [NSEvent removeMonitor:s_ShortcutMonitor];
        [s_ShortcutMonitor release];
        s_ShortcutMonitor = nil;
    }
}

void MacIntegration::setDockBadge(const QString& text)
{
    @autoreleasepool {
        NSApp.dockTile.badgeLabel = text.isEmpty() ? nil : text.toNSString();
    }
}

bool MacIntegration::clipboardHasConcealedContent()
{
    @autoreleasepool {
        NSArray<NSPasteboardType>* types = [[NSPasteboard generalPasteboard] types];
        return [types containsObject:@"org.nspasteboard.ConcealedType"] ||
               [types containsObject:@"org.nspasteboard.TransientType"];
    }
}

long MacIntegration::windowNumber(QWindow* window)
{
    // Only a Cocoa window has an NSView behind winId(); the offscreen platform (screenshots) has none
    if (QGuiApplication::platformName() != QLatin1String("cocoa")) {
        return 0;
    }
    NSView* view = reinterpret_cast<NSView*>(window->winId());
    return view.window != nil ? view.window.windowNumber : 0;
}

bool MacIntegration::lowPowerModeEnabled()
{
    if (@available(macOS 12.0, *)) {
        return [[NSProcessInfo processInfo] isLowPowerModeEnabled];
    }
    return false;
}

namespace
{
    id s_StreamActivity = nil;
    int s_StreamActivityCount = 0;
    id s_PowerStateObserver = nil;

    // The activity follows Low Power Mode while a stream runs: taken when it's off, dropped when
    // it's on. Main thread
    void matchStreamActivityToPowerState()
    {
        bool want = s_StreamActivityCount > 0 && !MacIntegration::lowPowerModeEnabled();
        if (want && s_StreamActivity == nil) {
            s_StreamActivity = [[[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiated | NSActivityLatencyCritical
                                                                               reason:@"Streaming"] retain];
        }
        else if (!want && s_StreamActivity != nil) {
            [[NSProcessInfo processInfo] endActivity:s_StreamActivity];
            [s_StreamActivity release];
            s_StreamActivity = nil;
        }
    }

    CFRunLoopObserverRef s_RunLoopProbe = nullptr;
    std::function<void(double)> s_RunLoopProbeCallback;
    uint64_t s_RunLoopBusySince = 0;

    double machToMs(uint64_t ticks)
    {
        static mach_timebase_info_data_t timebase = [] {
            mach_timebase_info_data_t info;
            mach_timebase_info(&info);
            return info;
        }();
        return static_cast<double>(ticks) * timebase.numer / timebase.denom / 1e6;
    }
}

void MacIntegration::beginStreamActivity()
{
    @autoreleasepool {
        if (s_StreamActivityCount++ > 0) {
            return;
        }
        matchStreamActivityToPowerState();
        // Low Power Mode can change mid-stream. macOS posts this on any thread; the main queue
        // brings it to the stream's (the main) thread, which runs it while SDL pumps events
        s_PowerStateObserver = [[[NSNotificationCenter defaultCenter] addObserverForName:NSProcessInfoPowerStateDidChangeNotification
                                                                                  object:nil
                                                                                   queue:[NSOperationQueue mainQueue]
                                                                              usingBlock:^(NSNotification*) {
            matchStreamActivityToPowerState();
        }] retain];
    }
}

void MacIntegration::endStreamActivity()
{
    @autoreleasepool {
        if (s_StreamActivityCount == 0 || --s_StreamActivityCount > 0) {
            return;
        }
        if (s_PowerStateObserver != nil) {
            [[NSNotificationCenter defaultCenter] removeObserver:s_PowerStateObserver];
            [s_PowerStateObserver release];
            s_PowerStateObserver = nil;
        }
        matchStreamActivityToPowerState();
    }
}

void MacIntegration::startRunLoopProbe(std::function<void(double busyMs)> onBusy)
{
    stopRunLoopProbe();
    s_RunLoopProbeCallback = std::move(onBusy);
    s_RunLoopBusySince = 0;
    // After waiting: the run loop starts working; before waiting (or exiting a nested run, as
    // SDL's event pump does): it's done. The time between is time SDL couldn't read controllers
    s_RunLoopProbe = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault,
                                                        kCFRunLoopAfterWaiting | kCFRunLoopBeforeWaiting | kCFRunLoopExit,
                                                        true, 0, ^(CFRunLoopObserverRef, CFRunLoopActivity activity) {
        uint64_t now = mach_absolute_time();
        if (activity == kCFRunLoopAfterWaiting) {
            s_RunLoopBusySince = now;
        }
        else if (s_RunLoopBusySince != 0) {
            double busy = machToMs(now - s_RunLoopBusySince);
            s_RunLoopBusySince = 0;
            if (s_RunLoopProbeCallback) {
                s_RunLoopProbeCallback(busy);
            }
        }
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(), s_RunLoopProbe, kCFRunLoopCommonModes);
}

void MacIntegration::stopRunLoopProbe()
{
    if (s_RunLoopProbe != nullptr) {
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), s_RunLoopProbe, kCFRunLoopCommonModes);
        CFRelease(s_RunLoopProbe);
        s_RunLoopProbe = nullptr;
    }
    s_RunLoopProbeCallback = nullptr;
}

void MacIntegration::stayInBackground()
{
    static id s_LaunchObserver = nil;
    static id s_Activity = nil;
    @autoreleasepool {
        // An app with nothing on the screen is what App Nap slows down: its timers would drag
        if (s_Activity == nil) {
            s_Activity = [[[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                                         reason:@"Working in the background"] retain];
        }

        // Without NSApp yet (Qt makes it in QGuiApplication), as the launch finishes: before then
        // macOS hasn't put the app in the Dock, and Qt doesn't change the policy afterwards
        // without its foreground transform (QT_MAC_DISABLE_FOREGROUND_APPLICATION_TRANSFORM)
        if (s_LaunchObserver == nil) {
            s_LaunchObserver = [[[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationWillFinishLaunchingNotification
                                                                                  object:nil
                                                                                   queue:nil
                                                                              usingBlock:^(NSNotification*) {
                [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
            }] retain];
        }
        if (NSApp != nil) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        }
    }
}

bool MacIntegration::isRunningCopy(long pid)
{
    // This process has only just started, so it isn't the copy that left a record
    if (pid <= 0 || pid == static_cast<long>(getpid()) || kill(static_cast<pid_t>(pid), 0) != 0) {
        return false;
    }
    char other[PROC_PIDPATHINFO_MAXSIZE];
    char self[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(static_cast<int>(pid), other, sizeof(other)) <= 0 ||
        proc_pidpath(getpid(), self, sizeof(self)) <= 0) {
        return false;
    }
    // By the program's name, not its path: a copy somewhere else (a build CI runs on this Mac, one
    // opened from a disk image) mustn't hand back what the installed copy is holding off
    const char* otherName = strrchr(other, '/');
    const char* selfName = strrchr(self, '/');
    return strcmp(otherName != nullptr ? otherName + 1 : other, selfName != nullptr ? selfName + 1 : self) == 0;
}
