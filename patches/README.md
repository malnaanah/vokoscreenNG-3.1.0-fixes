Patches for vokoscreenNG 3.1.0
==============================

The patches in this folder are a numbered series. They apply in ascending
order to the pristine vokoscreenNG 3.1.0 source (git tag 3.1.0):

    cd vokoscreenNG-3.1.0
    patch -p1 < patches/001-recording-finished-osd.patch
    patch -p1 < patches/002-countdown-flicker.patch
    patch -p1 < patches/003-titlebar-with-fixes.patch

or, if the source is a git repository:

    git apply patches/001-recording-finished-osd.patch
    git apply patches/002-countdown-flicker.patch
    git apply patches/003-titlebar-with-fixes.patch

The result is the source that is packaged by ../build.sh.


Numbering
---------

    patches/NNN-short-description.patch

NNN is a three digit number (001, 002, ...). A new patch always gets the
next free number. The current file of a patch always keeps its number; the
number never changes, even when the patch content changes.


Versioning
----------

When a patch is changed, the previous version is kept as a versioned copy
before the current file is overwritten:

    NNN-short-description-vN.patch

N starts at 1 and is increased with every change of that patch, so no
version of a patch is lost. Only the current patches are part of this
folder.


Contents
--------

001-recording-finished-osd.patch
    Adds the option "Recording Finished" directly below "Countdown".
    After a screen recording has been stopped, the message
    "Recording Finished" is shown in the middle of the screen for 0 - 5
    seconds (slider, 0 = disabled). The message does not block mouse or
    keyboard input. Also lowers the maximum of the countdown slider to 5
    seconds and adds the new translation string to all shipped languages.

002-countdown-flicker.patch
    Fixes the countdown flickering into the first frames of a recording.
    The countdown window is made invisible immediately (window opacity 0)
    and the start of the recording is delayed by 300 ms, so a compositor
    fade-out of the window cannot be captured. Additionally a still visible
    "Recording Finished" message is hidden when a new recording is started.

003-titlebar-with-fixes.patch
    Adds "(with fixes)" after the application name in the window title, so
    the title bar shows "vokoscreenNG (with fixes) 3.1.0". Both the X11 and
    the Wayland main windows are updated.


Background of 002 (countdown flicker)
-------------------------------------

The problem is not reported in the vokoscreenNG issue tracker (searched on
2026-10-22) and the current upstream source still hides the countdown
window and starts the recording in the same event loop turn, so there is no
upstream fix to backport.

Cause: vokoscreenNG hides the countdown window and immediately starts the
recording. With an active compositor (KWin, Mutter, ...) a hidden window is
not removed from the screen at once, it is faded out (KWin's "Fade" effect
uses 250 ms by default). If the screen capture starts while the window is
still fading, the fading countdown is part of the first recorded frames.
This is timing dependent, so it happens only "sometimes" - typically with a
short or zero "Wait before recording" setting or on a slow system.

Fix: the window opacity is set to 0 before the window is hidden, so a
compositor fade-out shows nothing, and the recording is started 300 ms
later, when the window manager has removed the window and the screen has
been repainted. Starting a new recording also hides a still visible
"Recording Finished" message, which would otherwise be recorded in the same
way.
