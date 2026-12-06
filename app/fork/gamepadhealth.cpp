#include "gamepadhealth.h"

#include <algorithm>
#include <cstdio>

namespace GamepadHealth
{

Monitor::Monitor(double reportEveryMs)
    : m_ReportEveryMs(reportEveryMs)
{
}

void Monitor::gamepadEvent(double nowMs, double lagMs)
{
    if (m_FirstMs < 0) {
        m_FirstMs = nowMs;
    }
    if (m_WindowStartMs < 0) {
        m_WindowStartMs = nowMs;
    }
    if (m_LastEventMs >= 0) {
        double gap = nowMs - m_LastEventMs;
        if (gap < k_IdleGapMs) {
            m_Total.longestGapMs = std::max(m_Total.longestGapMs, gap);
            m_Window.longestGapMs = std::max(m_Window.longestGapMs, gap);
        }
    }
    m_LastEventMs = nowMs;
    lagMs = std::max(lagMs, 0.0);
    m_Total.longestLagMs = std::max(m_Total.longestLagMs, lagMs);
    m_Window.longestLagMs = std::max(m_Window.longestLagMs, lagMs);
}

void Monitor::axisEvent(double nowMs, double lagMs, int merged)
{
    gamepadEvent(nowMs, lagMs);
    m_Total.axisEvents++;
    m_Window.axisEvents++;
    m_Total.merged += std::max(merged, 0);
    m_Window.merged += std::max(merged, 0);
}

void Monitor::buttonEvent(double nowMs, double lagMs)
{
    gamepadEvent(nowMs, lagMs);
    m_Total.buttonEvents++;
    m_Window.buttonEvents++;
}

void Monitor::handled(double handlerUs)
{
    m_Total.longestHandlerUs = std::max(m_Total.longestHandlerUs, handlerUs);
    m_Window.longestHandlerUs = std::max(m_Window.longestHandlerUs, handlerUs);
}

void Monitor::sent()
{
    m_Total.sends++;
    m_Window.sends++;
}

void Monitor::loopTurn(double loopMs)
{
    m_Total.longestLoopMs = std::max(m_Total.longestLoopMs, loopMs);
    m_Window.longestLoopMs = std::max(m_Window.longestLoopMs, loopMs);
    if (loopMs >= k_StallMs) {
        m_Total.loopStalls++;
        m_Window.loopStalls++;
    }
}

void Monitor::runLoopBusy(double busyMs)
{
    m_Total.longestRunLoopMs = std::max(m_Total.longestRunLoopMs, busyMs);
    m_Window.longestRunLoopMs = std::max(m_Window.longestRunLoopMs, busyMs);
    if (busyMs >= k_StallMs) {
        m_Total.runLoopStalls++;
        m_Window.runLoopStalls++;
    }
}

std::string Monitor::describe(const Counters& c, double seconds, const std::string& extra)
{
    char line[512];
    long events = c.axisEvents + c.buttonEvents;
    std::snprintf(line, sizeof(line),
                  "%ld events in %.0f s (%.0f/s; %ld axis, %ld button), %ld sends, %ld axis events folded in; "
                  "longest gap %.1f ms, SDL lag up to %.0f ms, handler up to %.0f us; "
                  "event loop up to %.1f ms (%ld stalls of %.0f ms+), main run loop busy up to %.1f ms (%ld stalls)",
                  events, seconds, seconds > 0 ? events / seconds : 0.0, c.axisEvents, c.buttonEvents, c.sends,
                  c.merged, c.longestGapMs, c.longestLagMs, c.longestHandlerUs, c.longestLoopMs, c.loopStalls,
                  k_StallMs, c.longestRunLoopMs, c.runLoopStalls);
    std::string out = line;
    if (!extra.empty()) {
        out += "; " + extra;
    }
    return out;
}

std::string Monitor::report(double nowMs, const std::string& extra)
{
    if (m_WindowStartMs < 0 || nowMs - m_WindowStartMs < m_ReportEveryMs) {
        return std::string();
    }
    std::string line;
    if (m_Window.axisEvents + m_Window.buttonEvents > 0) {
        line = describe(m_Window, (nowMs - m_WindowStartMs) / 1000.0, extra);
    }
    m_Window = Counters();
    m_WindowStartMs = nowMs;
    return line;
}

std::string Monitor::summary(const std::string& extra) const
{
    if (m_FirstMs < 0) {
        return std::string();
    }
    return describe(m_Total, (m_LastEventMs - m_FirstMs) / 1000.0, extra);
}

}
