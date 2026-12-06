#include "forkinputthread.h"

#include <chrono>

#ifdef __APPLE__
#include <pthread.h>
#include <sys/qos.h>
#endif

#include "SDL_compat.h"
#include "forkpreferences.h"

ForkInputThread::ForkInputThread(const std::atomic<int>& openGamepads)
    : m_OpenGamepads(openGamepads)
{
    if (!ForkPreferences::get()->gamepadThread()) {
        return;
    }
    m_Thread = std::thread([this] { run(); });
    SDL_LogInfo(SDL_LOG_CATEGORY_APPLICATION, "[fork] Gamepad: reading controllers on their own thread, every %d us", k_IntervalUs);
}

ForkInputThread::~ForkInputThread()
{
    m_Stop = true;
    if (m_Thread.joinable()) {
        m_Thread.join();
    }
}

void ForkInputThread::run()
{
#ifdef __APPLE__
    pthread_setname_np("LuzLunar gamepads");
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
#endif
    while (!m_Stop.load(std::memory_order_relaxed)) {
        // The main thread's lookups by device index hold this too (ForkJoystickLock in
        // gamepad.cpp): an update can rebuild sdl2-compat's device list, here on this thread
        SDL_LockJoysticks();
        SDL_JoystickUpdate();
        SDL_UnlockJoysticks();
        if (m_OpenGamepads.load(std::memory_order_relaxed) > 0) {
            std::this_thread::sleep_for(std::chrono::microseconds(k_IntervalUs));
        }
        else {
            // Nothing to read; the main thread's own updates still find a pad plugged in
            std::this_thread::sleep_for(std::chrono::milliseconds(k_IdleIntervalMs));
        }
    }
}
