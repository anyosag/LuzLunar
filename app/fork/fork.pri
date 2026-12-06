# Fork-only sources and resources (anyosag/moonlight-qt), included from app.pro. See FORK.md.

# LuzLunar is macOS-only and its QML uses Qt 6.8 APIs (Popup.popupType), which would otherwise
# only fail at runtime
!versionAtLeast(QT_VERSION, 6.8.0) {
    error("LuzLunar needs Qt 6.8 or later (found $$QT_VERSION)")
}

# The build ID from scripts/fork/build-mac.sh (qmake FORK_BUILD_ID=...), shown in Settings, and
# which CI run built this and whether from master, for over-the-air updates (forkupdater.cpp). They
# go in forkbuildinfo.h in the build folder, which only forkpreferences.cpp and forkupdater.cpp
# include: as defines for the whole app they changed every file's compile command at each build, so
# the compiler cache (build-mac.sh) could never reuse anything.
FORK_BUILD_INFO = "// This build's ID, run and channel, written by app/fork/fork.pri"
!isEmpty(FORK_BUILD_ID): FORK_BUILD_INFO += "$${LITERAL_HASH}define FORK_BUILD_ID \"$$FORK_BUILD_ID\""
!isEmpty(FORK_BUILD_RUN): FORK_BUILD_INFO += "$${LITERAL_HASH}define FORK_BUILD_RUN $$FORK_BUILD_RUN"
!isEmpty(FORK_BUILD_CHANNEL): FORK_BUILD_INFO += "$${LITERAL_HASH}define FORK_BUILD_CHANNEL \"$$FORK_BUILD_CHANNEL\""
# The Apple team an update may also be signed by (build-mac.sh, from LUZLUNAR_TEAM_ID)
!isEmpty(FORK_SIGNING_TEAM_ID): FORK_BUILD_INFO += "$${LITERAL_HASH}define FORK_SIGNING_TEAM_ID \"$$FORK_SIGNING_TEAM_ID\""
!write_file($$OUT_PWD/forkbuildinfo.h, FORK_BUILD_INFO) {
    error("Couldn't write forkbuildinfo.h")
}

SOURCES += \
    $$PWD/apolloclient.cpp \
    $$PWD/camera.cpp \
    $$PWD/camerarules.cpp \
    $$PWD/clientdisplay.cpp \
    $$PWD/clienthardware.cpp \
    $$PWD/clipbundle.cpp \
    $$PWD/clipboardsync.cpp \
    $$PWD/clipfiles.cpp \
    $$PWD/cursorrules.cpp \
    $$PWD/forkaspect.cpp \
    $$PWD/forkaspectratios.cpp \
    $$PWD/forkdebugchannel.cpp \
    $$PWD/forkdisplaycoordinator.cpp \
    $$PWD/forkdisplayextend.cpp \
    $$PWD/forkdisplaygroup.cpp \
    $$PWD/forkdisplayroute.cpp \
    $$PWD/forkroutememory.cpp \
    $$PWD/forkcursor.cpp \
    $$PWD/forkevents.cpp \
    $$PWD/forkgrouplaunch.cpp \
    $$PWD/forkhelper.cpp \
    $$PWD/forkhostmessages.cpp \
    $$PWD/forkhostpower.cpp \
    $$PWD/forkhostupdates.cpp \
    $$PWD/forkmic.cpp \
    $$PWD/forkimacsetup.cpp \
    $$PWD/forkhwrules.cpp \
    $$PWD/forkinput.cpp \
    $$PWD/forkkeymap.cpp \
    $$PWD/forklaunchargs.cpp \
    $$PWD/forklinkrules.cpp \
    $$PWD/forklocalnetwork.cpp \
    $$PWD/localnetworkrules.cpp \
    $$PWD/forkmacshortcuts.cpp \
    $$PWD/forkmultidisplay.cpp \
    $$PWD/forkmultitouch.cpp \
    $$PWD/forknetworklink.cpp \
    $$PWD/forkpcprefs.cpp \
    $$PWD/forkpcprobe.cpp \
    $$PWD/forkpolicy.cpp \
    $$PWD/forkpreferences.cpp \
    $$PWD/forkqml.cpp \
    $$PWD/forkstreamextensions.cpp \
    $$PWD/forksystemshortcuts.cpp \
    $$PWD/forktrackpad.cpp \
    $$PWD/forktrackpadgestures.cpp \
    $$PWD/forktrackpadpassthrough.cpp \
    $$PWD/forkupdater.cpp \
    $$PWD/forkupdaterules.cpp \
    $$PWD/forkvideoscaling.cpp \
    $$PWD/forkwakeoutside.cpp \
    $$PWD/forkpower.cpp \
    $$PWD/forkreconnect.cpp \
    $$PWD/streamsettings.cpp \
    $$PWD/adaptivebitrate.cpp \
    $$PWD/bitrateclient.cpp \
    $$PWD/forkbarreach.cpp \
    $$PWD/bitraterules.cpp \
    $$PWD/audiohealth.cpp \
    $$PWD/audiopacing.cpp \
    $$PWD/gamepadhealth.cpp \
    $$PWD/forkinputthread.cpp \
    $$PWD/hostpacing.cpp \
    $$PWD/macdrive.cpp \
    $$PWD/macdriverules.cpp \
    $$PWD/micrules.cpp \
    $$PWD/powernotice.cpp \
    $$PWD/sfsymbols.cpp \
    $$PWD/streamdiagnostics.cpp \
    $$PWD/streamprofiles.cpp \
    $$PWD/streamstats.cpp \
    $$PWD/windowchrome.cpp

HEADERS += \
    $$PWD/apolloclient.h \
    $$PWD/camera.h \
    $$PWD/camerarules.h \
    $$PWD/luzcamera.h \
    $$PWD/clientdisplay.h \
    $$PWD/clienthardware.h \
    $$PWD/clipbundle.h \
    $$PWD/clipboardsync.h \
    $$PWD/clipfiles.h \
    $$PWD/cursorrules.h \
    $$PWD/forkaspect.h \
    $$PWD/forkaspectratios.h \
    $$PWD/forkdebugchannel.h \
    $$PWD/forkdebugrules.h \
    $$PWD/forkdisplaycoordinator.h \
    $$PWD/forkdisplayextend.h \
    $$PWD/forkdisplaygroup.h \
    $$PWD/forkdisplayroute.h \
    $$PWD/forkroutememory.h \
    $$PWD/forkpointersync.h \
    $$PWD/forkcursor.h \
    $$PWD/forkmic.h \
    $$PWD/forkevents.h \
    $$PWD/forkgrouplaunch.h \
    $$PWD/forkhelper.h \
    $$PWD/forkhostmessages.h \
    $$PWD/forkhostpower.h \
    $$PWD/forkhostupdates.h \
    $$PWD/hostupdaterules.h \
    $$PWD/forkimacsetup.h \
    $$PWD/forkhwrules.h \
    $$PWD/forkinput.h \
    $$PWD/forkkeymap.h \
    $$PWD/forklaunchargs.h \
    $$PWD/forklinkrules.h \
    $$PWD/forklocalnetwork.h \
    $$PWD/localnetworkrules.h \
    $$PWD/signingrules.h \
    $$PWD/forkmacshortcuts.h \
    $$PWD/forkmultidisplay.h \
    $$PWD/forkmultitouch.h \
    $$PWD/forknetworklink.h \
    $$PWD/forkpcprefs.h \
    $$PWD/forkpcprobe.h \
    $$PWD/forkpolicy.h \
    $$PWD/forkpreferences.h \
    $$PWD/forkstreamextensions.h \
    $$PWD/forksystemshortcuts.h \
    $$PWD/forktrackpad.h \
    $$PWD/forktrackpadgestures.h \
    $$PWD/forktrackpadpassthrough.h \
    $$PWD/forkupdater.h \
    $$PWD/forkupdaterules.h \
    $$PWD/forkvideoscaling.h \
    $$PWD/hostcadence.h \
    $$PWD/hostpacing.h \
    $$PWD/luzcursor.h \
    $$PWD/luzmic.h \
    $$PWD/luztouchpad.h \
    $$PWD/adaptivebitrate.h \
    $$PWD/bitrateclient.h \
    $$PWD/barreach.h \
    $$PWD/forkbarreach.h \
    $$PWD/bitraterules.h \
    $$PWD/audiohealth.h \
    $$PWD/audiopacing.h \
    $$PWD/gamepadhealth.h \
    $$PWD/forkinputthread.h \
    $$PWD/bitratestate.h \
    $$PWD/macdrive.h \
    $$PWD/macdriverules.h \
    $$PWD/micrules.h \
    $$PWD/notchmenus.h \
    $$PWD/notchquality.h \
    $$PWD/forkpower.h \
    $$PWD/forkreconnect.h \
    $$PWD/powerrules.h \
    $$PWD/wakesetuprules.h \
    $$PWD/wakeoutsiderules.h \
    $$PWD/forkwakeoutside.h \
    $$PWD/reconnectrules.h \
    $$PWD/streamsettings.h \
    $$PWD/streamsettingsrules.h \
    $$PWD/notchstatus.h \
    $$PWD/pccardrules.h \
    $$PWD/pcorderrules.h \
    $$PWD/powernotice.h \
    $$PWD/screenshotharness.h \
    $$PWD/sfsymbols.h \
    $$PWD/streamdiagnostics.h \
    $$PWD/streamhistory.h \
    $$PWD/streamprofiles.h \
    $$PWD/streamstats.h \
    $$PWD/windowchrome.h \
    $$PWD/mac/camera_mac.h \
    $$PWD/mac/displaytiming.h \
    $$PWD/mac/forkcursor_mac.h \
    $$PWD/mac/gesturesuppressor_mac.h \
    $$PWD/mac/macdrivesetup.h \
    $$PWD/mac/macintegration.h \
    $$PWD/mac/mic_mac.h \
    $$PWD/mac/multidisplay_mac.h \
    $$PWD/mac/networklink.h \
    $$PWD/mac/notchbar.h \
    $$PWD/mac/notchbattery_mac.h \
    $$PWD/mac/notchmenus_mac.h \
    $$PWD/mac/notchreach_mac.h \
    $$PWD/mac/notchstatus_mac.h \
    $$PWD/mac/pasteboard.h \
    $$PWD/mac/selfupdate_mac.h \
    $$PWD/mac/trackpadcapture_mac.h \
    $$PWD/updatekey.h

macx {
    SOURCES += \
        $$PWD/screenshotharness.cpp \
        $$PWD/mac/camera_mac.mm \
        $$PWD/mac/clienthardware_mac.mm \
        $$PWD/mac/displaytiming_mac.mm \
        $$PWD/mac/forkcursor_mac.mm \
        $$PWD/mac/gesturesuppressor_mac.mm \
        $$PWD/mac/macdrivesetup_mac.mm \
        $$PWD/mac/macintegration.mm \
        $$PWD/mac/mic_mac.mm \
        $$PWD/mac/multidisplay_mac.mm \
        $$PWD/mac/networklink_mac.mm \
        $$PWD/mac/notchbar.mm \
        $$PWD/mac/notchbattery_mac.mm \
        $$PWD/mac/notchmenus_mac.mm \
        $$PWD/mac/notchreach_mac.mm \
        $$PWD/mac/notchstatus_mac.mm \
        $$PWD/mac/pasteboard_mac.mm \
        $$PWD/mac/power_mac.mm \
        $$PWD/mac/selfupdate_mac.mm \
        $$PWD/mac/sfsymbolprovider.mm \
        $$PWD/mac/trackpadcapture_mac.mm \
        $$PWD/mac/windowchrome_mac.mm

    # Rich clipboard sync: images through ImageIO, and zlib for the clipboard bundle (clipbundle.cpp)
    LIBS += -framework ImageIO -lz

    # This Mac's microphone on the PC: the default output and the microphones (mac/mic_mac.mm)
    LIBS += -framework CoreAudio -framework AudioToolbox

    # Trackpad passthrough's gesture blocker: the event tap and the Accessibility check
    LIBS += -framework ApplicationServices

    # Over-the-air updates: the new build's code signature against this one's (mac/selfupdate_mac.mm)
    LIBS += -framework Security

    # The notch bar's link badge: the interface's kind and network, and Wi-Fi's rate (mac/networklink_mac.mm)
    LIBS += -framework SystemConfiguration -framework CoreWLAN

    # The Mac drive: the account and File Sharing's shares from the local directory (mac/macdrivesetup_mac.mm)
    LIBS += -framework OpenDirectory

    # The notch bar's battery: the power sources and the battery's registry entry (mac/power_mac.mm)
    LIBS += -framework IOKit
    DEFINES += CLIPBUNDLE_WITH_ZLIB
}

RESOURCES += \
    $$PWD/fork.qrc
