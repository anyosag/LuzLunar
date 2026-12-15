// Tests for app/fork/mac/pasteboard_mac.mm on a private named pasteboard (never the real clipboard).
// A standalone program for the fork's CI:
//   clang++ -std=c++17 -DCLIPBUNDLE_WITH_ZLIB -Iapp tests/fork/pasteboard_test.mm app/fork/mac/pasteboard_mac.mm
//       app/fork/clipbundle.cpp -framework AppKit -framework ImageIO -lz -o pasteboard_test

#include "fork/mac/pasteboard.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#import <AppKit/AppKit.h>
#include <unistd.h>

static int s_Failures = 0;

#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
            s_Failures++; \
        } \
    } while (0)

static const clipbundle::item* find(const MacPasteboard::Snapshot& snapshot, const char* type)
{
    for (const clipbundle::item& it : snapshot.items) {
        if (it.type == type) {
            return &it;
        }
    }
    return nullptr;
}

// A 3x2 image with an alpha channel, encoded by AppKit
static NSData* makeImage(NSBitmapImageFileType type)
{
    NSBitmapImageRep* rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr pixelsWide:3 pixelsHigh:2
                                                                  bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                       isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                    bytesPerRow:0 bitsPerPixel:0] autorelease];
    memset(rep.bitmapData, 0x80, rep.bytesPerRow * 2);
    return type == NSBitmapImageFileTypeTIFF ? [rep TIFFRepresentation] : [rep representationUsingType:type properties:@{}];
}

int main()
{
    @autoreleasepool {
        std::string name = "com.luzlunar.pasteboard-test." + std::to_string(getpid());
        NSPasteboard* pasteboard = [NSPasteboard pasteboardWithName:@(name.c_str())];

        // Formatted text
        long count = MacPasteboard::write({ { "text/rtf", "{\\rtf1 \\b bold\\b0 }" },
                                            { "text/html", "<p>caf\xC3\xA9</p>" },
                                            { "text/plain", "caf\xC3\xA9\nline 2" } },
                                          false, name);
        if (count == 0) {
            std::printf("skipped: no pasteboard service here\n");
            return 0;
        }
        CHECK(count == MacPasteboard::changeCount(name));

        MacPasteboard::Snapshot text = MacPasteboard::read(name);
        CHECK(text.changeCount == count);
        CHECK(!text.concealed && !text.fileCopy);
        const clipbundle::item* plain = find(text, "text/plain");
        const clipbundle::item* rtf = find(text, "text/rtf");
        const clipbundle::item* html = find(text, "text/html");
        CHECK(plain != nullptr && plain->data == "caf\xC3\xA9\nline 2");
        CHECK(rtf != nullptr && rtf->data == "{\\rtf1 \\b bold\\b0 }");
        // Written with a charset declaration so apps read the UTF-8 correctly
        CHECK(html != nullptr && html->data.find("<p>caf\xC3\xA9</p>") != std::string::npos && html->data.find("utf-8") != std::string::npos);
        CHECK(!text.items.empty() && text.items.back().type == "text/plain");

        // An image copy round-trips as PNG
        NSData* png = makeImage(NSBitmapImageFileTypePNG);
        std::string pngBytes(static_cast<const char*>(png.bytes), png.length);
        CHECK(MacPasteboard::write({ { "image/png", pngBytes } }, false, name) != 0);
        MacPasteboard::Snapshot image = MacPasteboard::read(name);
        const clipbundle::item* readPng = find(image, "image/png");
        CHECK(readPng != nullptr && readPng->data == pngBytes);

        // Bytes that aren't the declared format aren't written
        NSData* tiffBytes = makeImage(NSBitmapImageFileTypeTIFF);
        CHECK(MacPasteboard::write({ { "image/png", std::string(static_cast<const char*>(tiffBytes.bytes), tiffBytes.length) }, { "text/plain", "caption" } }, false, name) != 0);
        CHECK(![[pasteboard types] containsObject:NSPasteboardTypePNG]);
        CHECK([[pasteboard types] containsObject:NSPasteboardTypeString]);

        // A TIFF-only image (what many Mac apps copy) is converted to PNG
        [pasteboard clearContents];
        [pasteboard setData:makeImage(NSBitmapImageFileTypeTIFF) forType:NSPasteboardTypeTIFF];
        MacPasteboard::Snapshot tiff = MacPasteboard::read(name);
        const clipbundle::item* converted = find(tiff, "image/png");
        CHECK(converted != nullptr && converted->data.compare(0, 8, std::string("\x89PNG\r\n\x1a\n", 8)) == 0);

        // An Excel-like copy (text before a rendered picture) doesn't send the picture
        [pasteboard clearContents];
        NSPasteboardItem* range = [[[NSPasteboardItem alloc] init] autorelease];
        [range setString:@"1\t2" forType:NSPasteboardTypeString];
        [range setData:makeImage(NSBitmapImageFileTypeTIFF) forType:NSPasteboardTypeTIFF];
        [pasteboard writeObjects:@[range]];
        MacPasteboard::Snapshot cells = MacPasteboard::read(name);
        CHECK(find(cells, "text/plain") != nullptr);
        CHECK(find(cells, "image/png") == nullptr);

        // Private content is marked and detected
        CHECK(MacPasteboard::write({ { "text/plain", "secret" } }, true, name) != 0);
        CHECK(MacPasteboard::read(name).concealed);

        // A Finder file copy: its paths, in order, and no image
        [pasteboard clearContents];
        [pasteboard writeObjects:@[[NSURL fileURLWithPath:@"/System"], [NSURL fileURLWithPath:@"/etc/hosts"]]];
        MacPasteboard::Snapshot files = MacPasteboard::read(name);
        CHECK(files.fileCopy);
        CHECK(files.files.size() == 2);
        CHECK(files.files.size() == 2 && files.files[0] == "/System" && files.files[1] == "/etc/hosts");
        CHECK(find(files, "image/png") == nullptr);

        // Files written for a paste in Finder read back the same
        CHECK(MacPasteboard::writeFiles({ "/System", "/usr/bin" }, name) != 0);
        MacPasteboard::Snapshot written = MacPasteboard::read(name);
        CHECK(written.fileCopy);
        CHECK(written.files == std::vector<std::string>({ "/System", "/usr/bin" }));
        CHECK(MacPasteboard::writeFiles({}, name) == 0);

        // Office's drawing format keeps its Mac name
        CHECK(MacPasteboard::write({ { "ms/gvml", std::string("PK\x05\x06", 4) + std::string(18, '\0') } }, false, name) != 0);
        CHECK([[pasteboard types] containsObject:@"com.microsoft.Art--GVML-ClipFormat"]);
        CHECK(find(MacPasteboard::read(name), "ms/gvml") != nullptr);

        // Text with an unpaired surrogate goes as text with U+FFFD, not as an empty item that would blank the PC
        {
            unichar broken[] = { 'a', 0xD800, 'b' };
            NSString* lone = [NSString stringWithCharacters:broken length:3];
            [pasteboard clearContents];
            [pasteboard setString:lone forType:NSPasteboardTypeString];
            MacPasteboard::Snapshot snapshot = MacPasteboard::read(name);
            const clipbundle::item* plain = find(snapshot, "text/plain");
            // AppKit stores such a string as nothing at all: no text item, and never an empty one
            CHECK(plain == nullptr || plain->data == "a\xEF\xBF\xBD" "b");
            for (const clipbundle::item& it : snapshot.items) {
                CHECK(!it.data.empty());
            }
            unichar onlyBroken[] = { 0xDC00 };
            [pasteboard clearContents];
            [pasteboard setString:[NSString stringWithCharacters:onlyBroken length:1] forType:NSPasteboardTypeString];
            for (const clipbundle::item& it : MacPasteboard::read(name).items) {
                CHECK(!it.data.empty());
            }
        }

        // An empty item isn't written, and when nothing else is left the clipboard stays as it was
        {
            CHECK(MacPasteboard::write({ { "text/plain", "keep me" } }, false, name) != 0);
            long before = MacPasteboard::changeCount(name);
            CHECK(MacPasteboard::write({ { "text/plain", "" } }, false, name) == 0);
            CHECK(MacPasteboard::write({ { "text/plain", "" }, { "text/html", "" } }, true, name) == 0);
            CHECK(MacPasteboard::changeCount(name) == before);
            CHECK(MacPasteboard::read(name).items.size() >= 1 && find(MacPasteboard::read(name), "text/plain")->data == "keep me");
            CHECK(MacPasteboard::write({ { "text/plain", "" }, { "text/html", "<b>x</b>" } }, false, name) != 0);
            MacPasteboard::Snapshot mixed = MacPasteboard::read(name);
            CHECK(find(mixed, "text/html") != nullptr);
            CHECK(![[pasteboard types] containsObject:NSPasteboardTypeString]);
        }

        [pasteboard releaseGlobally];
    }

    if (s_Failures > 0) {
        std::printf("%d check(s) failed\n", s_Failures);
        return 1;
    }
    std::printf("All pasteboard tests passed\n");
    return 0;
}
