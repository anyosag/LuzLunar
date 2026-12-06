#pragma once

#include <string>

// [fork] What a stream's gamepad input went through on the Mac before it left for the PC, for the
// log: plain C++, no SDL or Qt, so tests can build it alone. The input handler reports each gamepad
// axis and button event (how late SDL delivered it, how many queued axis events it folded in, how
// long handling it took), the stream's loop reports how long it spent between waits for events,
// and the main run loop probe (MacIntegration::startRunLoopProbe()) how long the run loop was busy, which is time
// SDL couldn't read the controller. Every 10 s that had gamepad input, and at the stream's end, it
// gives a line; the caller adds moonlight-common-c's figures (LiGetForkInputStats()).
namespace GamepadHealth
{
    // What sits in SDL's queue, for the axis handler's fold (axisEventsToFold())
    struct QueuedKind {
        enum Kind { GamepadAxis, RawJoystick, Other } kind;
        int gamepad; // GamepadAxis only
    };

    // How many queued axis events of `gamepad` the axis handler may fold into one send. SDL3 queues
    // each report's gamepad event just before the raw joystick event it came from (the gamepad
    // layer is an event watcher, and SDL_PushEvent() calls watchers before queueing), so the queue
    // reads [gamepad axis][joystick axis][gamepad axis][joystick axis]... Raw joystick input events
    // are skipped (nothing here handles them), and the count stops at anything else: a button, a
    // sensor or touchpad event, another gamepad's axis, a key. Nothing later is sent ahead of a
    // button that came first, which is why it doesn't peek by type as upstream did
    inline int axisEventsToFold(const QueuedKind* queue, int count, int gamepad)
    {
        int fold = 0;
        for (int i = 0; i < count; i++) {
            if (queue[i].kind == QueuedKind::RawJoystick) {
                continue;
            }
            if (queue[i].kind != QueuedKind::GamepadAxis || queue[i].gamepad != gamepad) {
                break;
            }
            fold++;
        }
        return fold;
    }

    // At most this many queued events are looked at for a fold
    constexpr int k_FoldPeek = 32;

    // A gap this long between gamepad events is the player not touching the pad, not a delay
    constexpr double k_IdleGapMs = 100;
    // A run loop or event loop stretch this long held up reading the controller (SDL reads it
    // every 1 ms otherwise)
    constexpr double k_StallMs = 2;

    struct Counters {
        long axisEvents = 0;
        long buttonEvents = 0;
        long merged = 0;              // queued axis events folded into one send
        long sends = 0;
        double longestGapMs = 0;      // between gamepad events, under k_IdleGapMs
        double longestLagMs = 0;      // SDL's event timestamp to handling (ms resolution)
        double longestHandlerUs = 0;
        double longestLoopMs = 0;     // the stream's loop between waits for events
        long loopStalls = 0;          // ... k_StallMs or longer
        double longestRunLoopMs = 0;  // the main run loop busy (timers, blocks, display link)
        long runLoopStalls = 0;       // ... k_StallMs or longer
    };

    class Monitor
    {
    public:
        explicit Monitor(double reportEveryMs = 10000);

        // A gamepad axis event at nowMs (any steady clock in ms), lagMs after SDL stamped it,
        // with `merged` more queued axis events folded into the same send
        void axisEvent(double nowMs, double lagMs, int merged);
        void buttonEvent(double nowMs, double lagMs);
        void handled(double handlerUs);
        void sent();

        // The stream's loop spent loopMs between two waits for events
        void loopTurn(double loopMs);
        // The main run loop was busy for busyMs in one pass
        void runLoopBusy(double busyMs);

        // Whether report() would close a window now, so the caller can gather `extra` only then
        bool due(double nowMs) const { return m_WindowStartMs >= 0 && nowMs - m_WindowStartMs >= m_ReportEveryMs; }

        // A line once reportEveryMs have passed since the last one and gamepad events came in
        // that time; empty otherwise. `extra` (moonlight-common-c's figures) is appended
        std::string report(double nowMs, const std::string& extra = std::string());

        // The whole stream; empty if no gamepad event came
        std::string summary(const std::string& extra = std::string()) const;

        const Counters& total() const { return m_Total; }

    private:
        void gamepadEvent(double nowMs, double lagMs);
        static std::string describe(const Counters& c, double seconds, const std::string& extra);

        double m_ReportEveryMs;
        double m_WindowStartMs = -1;
        double m_FirstMs = -1;
        double m_LastEventMs = -1;
        Counters m_Total;
        Counters m_Window;
    };
}
