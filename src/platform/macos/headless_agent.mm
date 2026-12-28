#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <csignal>
#include <cstdio>
#include <cstring>

extern "C" bool MacHeadlessDisplayAvailable();
extern "C" uint32_t MacHeadlessDisplayID();
extern "C" int MacHeadlessDisplaySetEnabled(bool enabled);

static volatile std::sig_atomic_t stopping = 0;
static void stopAgent(int) { stopping = 1; }
static void displayChanged(CGDirectDisplayID, CGDisplayChangeSummaryFlags, void *) {}

static int anotherDisplayPresent() {
    CGDirectDisplayID ids[32];
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(32, ids, &count) != kCGErrorSuccess) return -1;
    const auto owned = MacHeadlessDisplayID();
    for (uint32_t i = 0; i < count; ++i) {
        if (ids[i] != owned && CGDisplayModelNumber(ids[i]) != 0x76697274) return 1;
    }
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *config = [NSHomeDirectory() stringByAppendingPathComponent:
            @"Library/Application Support/RustDeskHeadless"];
        // An isolated config directory lets SSH tests avoid changing user settings.
        if (argc == 4 && std::strcmp(argv[2], "--config-dir") == 0)
            config = [NSString stringWithUTF8String:argv[3]];
        else if (argc != 2) {
            std::fprintf(stderr, "Usage: rustdesk-headless-display --agent|--enable|--disable|--status\n");
            return 2;
        }
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *disabled = [config stringByAppendingPathComponent:@"disabled"];
        if (std::strcmp(argv[1], "--disable") == 0 || std::strcmp(argv[1], "--enable") == 0) {
            NSError *error = nil;
            if (![files createDirectoryAtPath:config withIntermediateDirectories:YES attributes:nil error:&error]) {
                std::fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
                return 1;
            }
            if (std::strcmp(argv[1], "--disable") == 0) {
                if (![@"disabled\n" writeToFile:disabled atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
                    std::fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
                    return 1;
                }
            } else if ([files fileExistsAtPath:disabled] && ![files removeItemAtPath:disabled error:&error]) {
                std::fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
                return 1;
            }
            std::puts("Saved. A running login agent applies this within one second.");
            return 0;
        }
        if (std::strcmp(argv[1], "--status") == 0) {
            std::printf("API available: %s; enabled: %s; other display: %d\n",
                MacHeadlessDisplayAvailable() ? "yes" : "no",
                [files fileExistsAtPath:disabled] ? "no" : "yes", anotherDisplayPresent());
            return 0;
        }
        if (std::strcmp(argv[1], "--agent") != 0) return 2;
        if (!MacHeadlessDisplayAvailable()) {
            std::fprintf(stderr, "macOS virtual display API is unavailable\n");
            return 1;
        }
        if (CGDisplayRegisterReconfigurationCallback(displayChanged, nullptr) != kCGErrorSuccess) {
            std::fprintf(stderr, "Cannot subscribe to display changes\n");
            return 1;
        }
        std::signal(SIGTERM, stopAgent);
        std::signal(SIGINT, stopAgent);
        int lastResult = 0;
        while (!stopping) {
            @autoreleasepool {
                const int other = anotherDisplayPresent();
                if (other >= 0) {
                    const bool enable = other == 0 && ![files fileExistsAtPath:disabled];
                    const int result = MacHeadlessDisplaySetEnabled(enable);
                    if (result != lastResult || result > 0) {
                        std::printf("display operation=%d owned=%u enabled=%d\n", result, MacHeadlessDisplayID(), enable);
                        std::fflush(stdout);
                    }
                    lastResult = result;
                }
            }
            // CoreGraphics delivers hotplug notifications through this run loop.
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, false);
        }
        MacHeadlessDisplaySetEnabled(false);
        CGDisplayRemoveReconfigurationCallback(displayChanged, nullptr);
        std::puts("Owned display released; agent stopped.");
        return 0;
    }
}
