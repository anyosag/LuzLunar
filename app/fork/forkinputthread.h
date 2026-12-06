#pragma once

#include <atomic>
#include <thread>

// [fork] Reads controllers on a thread of their own while a stream runs, when Settings › Gamepads ›
// "Read controllers on their own thread" is on (ForkPreferences::gamepadThread()).
//
// SDL reads controllers when the main thread pumps events: with a gamepad open, SDL wakes the
// stream's wait every 1 ms to do it, so a report waits half a millisecond on average before it's
// even read. This thread calls SDL_JoystickUpdate() every 250 us instead, at user-interactive QoS.
// SDL locks the joysticks itself (SDL_UpdateJoysticks() in SDL3), so it can run beside the main
// thread's own updates. The events it produces go on SDL's queue, which wakes the main thread at
// once (SDL_SendWakeupEvent()), and are handled there as before: the handlers, combos, mouse
// emulation and everything they touch stay on the main thread, so nothing new needs locking.
// It doesn't help while the main thread is busy; the gamepad log (gamepadhealth.h) shows that.
// With no gamepad open it reads every k_IdleIntervalMs instead, so a stream without one doesn't
// wake 4000 times a second for nothing; the input handler keeps the count (forkOpenGamepads()). It
// mustn't ask SDL for the count itself: SDL_NumJoysticks() rebuilds sdl2-compat's device list,
// which the main thread may be reading. Each update holds SDL_LockJoysticks(), which in
// sdl2-compat is a mutex of its own that nothing else takes: an update that finds a device
// rebuilds that list here (sdl2-compat's event filter), so the main thread's lookups by device
// index hold it too.
class ForkInputThread
{
public:
    // Starts the thread if the setting is on; a no-op otherwise. `openGamepads` must outlive it.
    // Main thread
    explicit ForkInputThread(const std::atomic<int>& openGamepads);
    ~ForkInputThread();

    ForkInputThread(const ForkInputThread&) = delete;
    ForkInputThread& operator=(const ForkInputThread&) = delete;

    static constexpr int k_IntervalUs = 250;
    static constexpr int k_IdleIntervalMs = 20;

private:
    void run();

    const std::atomic<int>& m_OpenGamepads;
    std::atomic<bool> m_Stop { false };
    std::thread m_Thread;
};
