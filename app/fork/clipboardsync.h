#pragma once

#include <functional>
#include <memory>

#include <QString>

#include "SDL_compat.h"
#include "apolloclient.h"

class NvComputer;

// Syncs the clipboard with an Apollo host during a stream through Apollo's /actions/clipboard
// endpoint. Lives on the SDL main thread. Requests run one at a time on a worker thread, and their
// results come back as SDL events, because the Qt event loop is paused while streaming.
//
// On macOS with LuzLunar's Apollo build, text, formatting (RTF and HTML), images and Office content
// travel together as a clipbundle (type=bundle, see clipbundle.h), and only clipboard content that
// changed is transferred. Other hosts, and other platforms, sync plain text (type=text).
//
// Files copied in Finder or Explorer go too, when the host offers them and Apollo gives this device
// its File Upload and File Download permissions: their list travels in the bundle and their contents
// in chunks (type=file), and the other side's clipboard changes once they've all arrived. Copies from
// the PC land in LuzLunar's cache (clipfiles.h). Their progress shows on the Dock icon.
//
// Automatic mode sends the local clipboard when the stream starts or regains focus, and fetches
// the host's clipboard when the stream loses focus or ends. While the stream is in front it also
// keeps both in step (rich sync only): a Mac clipboard that changes (Universal Clipboard bringing
// an iPhone's or iPad's copy) is sent, and the PC's is checked every couple of seconds and put on
// the Mac's, where Universal Clipboard offers it to the iPhone and iPad. Those checks leave file
// copies for the stream's trip to the background. Ctrl+Option+Shift+U / G send and fetch
// manually in either mode.
class ClipboardSync
{
public:
    ClipboardSync(NvComputer* computer, bool automatic);
    ~ClipboardSync();

    ClipboardSync(const ClipboardSync&) = delete;
    ClipboardSync& operator=(const ClipboardSync&) = delete;

    void handleEvent(const SDL_Event& event);

    void sendToHost();
    void receiveFromHost();

    // Automatic sync for the rest of this stream, as Stream Control Center's switch sets it. Off,
    // the shortcuts still send and fetch. Turning it on sends the clipboard, as a stream's start does.
    void setAutomatic(bool automatic);
    bool automatic() const { return m_Automatic; }

    // Whether the PC syncs at all, for the switch: Unknown until Apollo's permissions arrive
    enum class Availability { Unknown, Available, NeedsApollo, NotAllowed };
    Availability availability() const;

    // LuzLunar put something on the Mac's clipboard itself (Copy Diagnostics). Automatic sync sends
    // it now, so fetching on focus loss doesn't replace it with what the PC copied before.
    void localClipboardChanged();

    // Messages go to the sink first, like LuzLunar's notch bar. When it returns false, they show
    // in Moonlight's status overlay.
    void setMessageSink(std::function<bool(const QString&)> sink);

    enum class Kind { Permissions, Upload, Download, Notice };

    struct Result {
        Kind kind;
        bool manual = false;
        ApolloClient::Response response;
        qint64 permissions = -1;
        QString text;           // text sync: the uploaded text
        bool rich = false;      // rich sync: the worker already applied the result
        bool failed = false;    // rich sync: response holds the failure to report
        long unsentCount = 0;   // uploads: a copy whose automatic upload failed for a reason that passes (its change count)
        QString toast;          // rich sync and notices: a message to show
        bool whenBack = false;  // the toast waits until the stream has focus again
        bool setBadge = false;  // file copies: badge replaces the text on the Dock icon
        QString badge;
        bool answered = false;  // permissions: the host answered serverinfo (permissions < 0 then means not Apollo)
        bool live = false;      // a check made while the stream is in front: failures stay in the log
    };

    struct Shared;

private:
    void upload(bool manual);
    void download(bool manual);
    void submit(Kind kind, bool manual, const QString& text = QString(), bool live = false);
    void liveTick();
    void processResults();
    void apply(const Result& result);
    void reportFailure(const Result& result);
    void noteAutomaticUpload(const Result& result);
    bool holdsUnsentCopy() const;
    void resetUploadRetries();
    void forgetUnsent();
    void downloadBeforeQuit();
    void showToast(const QString& text);
    void hideToast(unsigned generation);

    std::shared_ptr<Shared> m_Shared;
    bool m_Automatic;
    bool m_Rich;                // rich sync through the Mac pasteboard
    bool m_HostSupportsSync;    // false once the host turns out not to be Apollo
    bool m_PermissionsKnown;
    bool m_CanSend;
    bool m_CanReceive;
    bool m_AutoFailureShown;    // an automatic sync failed and said so; once per stream
    bool m_HasFocus;
    QString m_ToastWhenBack;    // a message that came while the stream was in the background
    bool m_BadgeShown;          // a file copy's progress is on the Dock icon
    QString m_LastKnownHost;    // text sync: what we believe the host's clipboard holds, with LF line endings
    QString m_PendingUpload;    // text sync
    QString m_ToastText;
    unsigned m_ToastGeneration;
    bool m_ToastShowing;
    std::function<bool(const QString&)> m_MessageSink;
    SDL_TimerID m_LiveTimer;
    long m_LiveChangeCount;     // the Mac pasteboard's change count the live checks last acted on
    unsigned m_LiveTicks;
    bool m_LiveFailureLogged;
    Uint32 m_UploadRetryAt;     // when the live checks send a failed automatic upload again; 0: none due
    Uint32 m_UploadRetryMs;     // the wait before that, longer after each failure
    unsigned m_UploadFailures;  // failures of the same copy, so retries stop after a few
    long m_UnsentCount;         // the Mac pasteboard's change count of a copy whose automatic upload failed and is waiting for its retries; 0: none
    long m_UploadKey;           // the copy that m_UploadFailures counts
    Uint32 m_PermissionsRetryAt;    // when the live checks ask for the permissions again after no answer; 0: none due
    Uint32 m_PermissionsRetryMs;
};
