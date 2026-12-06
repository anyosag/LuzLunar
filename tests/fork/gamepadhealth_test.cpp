// Tests for app/fork/gamepadhealth.*: what a stream's gamepad input went through on the Mac (gaps
// between events, SDL's lag, folded axis events, handler time, event loop and run loop stalls), and
// when it says so in the log. A standalone program, so CI builds it without the app:
//   clang++ -std=c++17 -Iapp tests/fork/gamepadhealth_test.cpp app/fork/gamepadhealth.cpp

#include "fork/gamepadhealth.h"

#include <cstdio>
#include <string>

using namespace GamepadHealth;

static int s_Failures = 0;

#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
            s_Failures++; \
        } \
    } while (0)

static bool contains(const std::string& text, const char* part)
{
    return text.find(part) != std::string::npos;
}

static void testEvents()
{
    Monitor monitor;
    CHECK(monitor.summary().empty());

    // A stick moving at 1 kHz for a second: 1000 axis events, each its own send
    for (int i = 0; i < 1000; i++) {
        monitor.axisEvent(i * 1.0, 0, 0);
        monitor.sent();
    }
    // One report waited: three queued axis events folded into one send, after a 3 ms gap
    monitor.axisEvent(1002, 1, 3);
    monitor.sent();
    monitor.buttonEvent(1003, 0);
    monitor.handled(40);
    monitor.sent();

    const Counters& c = monitor.total();
    CHECK(c.axisEvents == 1001 && c.buttonEvents == 1 && c.sends == 1002);
    CHECK(c.merged == 3);
    CHECK(c.longestGapMs == 3.0);
    CHECK(c.longestLagMs == 1.0);
    CHECK(c.longestHandlerUs == 40.0);
    CHECK(contains(monitor.summary(), "1002 events in 1 s"));
    CHECK(contains(monitor.summary(), "3 axis events folded in; longest gap 3.0 ms"));
}

static void testIdleIsNotAGap()
{
    // The player let go for two seconds: not a delay
    Monitor monitor;
    monitor.buttonEvent(0, 0);
    monitor.buttonEvent(2000, 0);
    monitor.buttonEvent(2005, 0);
    CHECK(monitor.total().longestGapMs == 5.0);
    // A negative lag (clocks a hair apart) counts as none
    monitor.axisEvent(2006, -1, 0);
    CHECK(monitor.total().longestLagMs == 0.0);
}

static void testStalls()
{
    Monitor monitor;
    monitor.loopTurn(0.2);
    monitor.loopTurn(2.5);      // a stall
    monitor.runLoopBusy(1.9);   // just under
    monitor.runLoopBusy(8.3);   // half a 60 Hz frame: a stall
    const Counters& c = monitor.total();
    CHECK(c.loopStalls == 1 && c.longestLoopMs == 2.5);
    CHECK(c.runLoopStalls == 1 && c.longestRunLoopMs == 8.3);
}

static void testReports()
{
    Monitor monitor(10000);
    monitor.axisEvent(0, 0, 0);
    CHECK(monitor.report(5000).empty());                    // too soon
    monitor.runLoopBusy(4);
    std::string first = monitor.report(10000, "enet: rtt 1 ms");
    CHECK(contains(first, "1 events in 10 s"));
    CHECK(contains(first, "main run loop busy up to 4.0 ms (1 stalls)"));
    CHECK(contains(first, "; enet: rtt 1 ms"));
    // A window without gamepad events says nothing, though the run loop stalled
    monitor.runLoopBusy(9);
    CHECK(monitor.report(20000).empty());
    // The next window starts empty
    monitor.buttonEvent(20001, 0);
    std::string third = monitor.report(30001);
    CHECK(contains(third, "0 axis, 1 button") && contains(third, "busy up to 0.0 ms (0 stalls)"));
    // The stream's summary keeps everything
    CHECK(monitor.total().runLoopStalls == 2 && monitor.total().longestRunLoopMs == 9.0);
}

static void testFoldRule()
{
    using K = QueuedKind;
    const K a3 { K::GamepadAxis, 3 }, a4 { K::GamepadAxis, 4 }, joy { K::RawJoystick, -1 }, other { K::Other, -1 };

    // SDL3's order: each gamepad axis event, then the joystick event it came from
    const K twoReports[] = { joy, a3, joy, a3, joy };
    CHECK(axisEventsToFold(twoReports, 5, 3) == 2);
    // A button between reports: the axis after it isn't sent ahead of it
    const K buttonBetween[] = { joy, a3, other, joy, a3 };
    CHECK(axisEventsToFold(buttonBetween, 5, 3) == 1);
    // Another gamepad's axis stops it too
    const K otherPad[] = { a4, a3 };
    CHECK(axisEventsToFold(otherPad, 2, 3) == 0);
    const K onlyJoystick[] = { joy, joy };
    CHECK(axisEventsToFold(onlyJoystick, 2, 3) == 0);
    CHECK(axisEventsToFold(nullptr, 0, 3) == 0);

    Monitor monitor(10000);
    CHECK(!monitor.due(50000));                 // nothing yet
    monitor.axisEvent(100, 0, 0);
    CHECK(!monitor.due(10099) && monitor.due(10100));
}

int main()
{
    testEvents();
    testIdleIsNotAGap();
    testStalls();
    testReports();
    testFoldRule();
    if (s_Failures) {
        std::printf("%d check(s) failed\n", s_Failures);
        return 1;
    }
    std::printf("gamepadhealth: all checks passed\n");
    return 0;
}
