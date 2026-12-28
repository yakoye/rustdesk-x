#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <algorithm>
#include <cassert>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <vector>
#include <unistd.h>

extern "C" bool MacHeadlessDisplayAvailable();
extern "C" int MacHeadlessDisplayNeeded();
extern "C" uint32_t MacHeadlessDisplayID();
extern "C" int MacHeadlessDisplaySetEnabled(bool enabled);

#ifdef RUSTDESK_MODE_PATH_TEST
extern "C" bool MacGetModeNum(CGDirectDisplayID, uint32_t *);
extern "C" bool MacGetModes(CGDirectDisplayID, uint32_t *, uint32_t *, bool *, uint32_t, uint32_t *);
extern "C" bool MacGetMode(CGDirectDisplayID, uint32_t *, uint32_t *);
extern "C" bool MacSetMode(CGDirectDisplayID, uint32_t, uint32_t, bool);
#endif

static std::vector<CGDirectDisplayID> online() {
    CGDirectDisplayID ids[32]; uint32_t count = 0;
    assert(CGGetOnlineDisplayList(32, ids, &count) == kCGErrorSuccess);
    return {ids, ids + count};
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && std::strcmp(argv[1], "--verify-removed") == 0) {
            const auto id = (CGDirectDisplayID)std::strtoul(argv[2], nullptr, 10);
            for (const auto current : online())
                if (current == id && CGDisplayVendorNumber(current) == 0x5255 && CGDisplayModelNumber(current) == 0x4844) return 1;
            return 0;
        }
        const auto before = online();
        assert(MacHeadlessDisplayID() == 0);
        assert(MacHeadlessDisplaySetEnabled(false) == 0);
        assert(online() == before);
        std::puts("PASS: disabled path preserves existing displays");
        if (argc != 2 || std::strcmp(argv[1], "--exercise") != 0) return 0;
        if (!MacHeadlessDisplayAvailable() || MacHeadlessDisplayNeeded() != 1) {
            std::puts("SKIP: virtual API unavailable or an existing non-fallback display is present");
            return 77;
        }
        const int created = MacHeadlessDisplaySetEnabled(true);
        std::printf("create result=%d\n", created);
        assert(created == 1);
        const auto id = MacHeadlessDisplayID();
        std::printf("owned display id=%u model=0x%x vendor=0x%x\n", id, CGDisplayModelNumber(id), CGDisplayVendorNumber(id));
        assert(id != 0);
        assert(MacHeadlessDisplaySetEnabled(true) == 0);
        assert(MacHeadlessDisplayID() == id);
        std::puts("PASS: creation is idempotent");
        const unsigned sizes[][2] = {{1024,768}, {1600,900}, {1280,720}, {1920,1080}, {2560,1440}, {3840,2160}};
        for (const auto &size : sizes) {
          @autoreleasepool {
            CFArrayRef modes = nullptr;
            for (int retry = 0; retry < 50; ++retry) {
                modes = CGDisplayCopyAllDisplayModes(id, nullptr);
                if (modes && CFArrayGetCount(modes) > 1) break;
                if (modes) CFRelease(modes);
                modes = nullptr;
                usleep(100000);
            }
            assert(modes != nullptr);
            bool switched = false;
            for (CFIndex i = 0; i < CFArrayGetCount(modes); ++i) {
                auto mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
                if (CGDisplayModeGetWidth(mode) == size[0] && CGDisplayModeGetHeight(mode) == size[1]) {
#ifndef RUSTDESK_MODE_PATH_TEST
                    assert(CGDisplaySetDisplayMode(id, mode, nullptr) == kCGErrorSuccess);
#endif
                    switched = true;
                    break;
                }
            }
            CFRelease(modes);
            assert(switched);
#ifdef RUSTDESK_MODE_PATH_TEST
            uint32_t widths[128], heights[128], count = 0, real = 0;
            bool hidpis[128];
            assert(MacGetModeNum(id, &count) && count > 1 && count <= 128);
            assert(MacGetModes(id, widths, heights, hidpis, 128, &real));
            bool listed = false;
            for (uint32_t i = 0; i < real; ++i)
                listed |= widths[i] == size[0] && heights[i] == size[1];
            assert(listed);
            assert(MacSetMode(id, size[0], size[1], true));
            uint32_t width = 0, height = 0;
            assert(MacGetMode(id, &width, &height));
            assert(width == size[0] && height == size[1]);
            std::printf("PASS: RustDesk enumeration/set/readback %ux%u (%u modes)\n", width, height, real);
#endif
            auto current = CGDisplayCopyDisplayMode(id);
            assert(current != nullptr);
            assert(CGDisplayModeGetWidth(current) == size[0]);
            assert(CGDisplayModeGetHeight(current) == size[1]);
            CGDisplayModeRelease(current);
            std::printf("PASS: actual mode readback %ux%u\n", size[0], size[1]);
          }
        }
        assert(MacHeadlessDisplaySetEnabled(false) == 1);
        assert(MacHeadlessDisplayID() == 0);
        assert(MacHeadlessDisplaySetEnabled(false) == 0);
        // A Foundation-only process can cache its old CG display list. Check
        // removal using a fresh read-only client connection to WindowServer.
        bool removed = false;
        for (int retry = 0; retry < 30; ++retry) {
            NSTask *probe = [[NSTask alloc] init];
            probe.executableURL = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[0]]];
            probe.arguments = @[@"--verify-removed", [@(id) stringValue]];
            NSError *error = nil;
            assert([probe launchAndReturnError:&error]);
            [probe waitUntilExit];
            removed = probe.terminationStatus == 0;
            if (removed) break;
            usleep(100000);
        }
        assert(removed);
        std::puts("PASS: only the owned virtual display was released");
    }
}
