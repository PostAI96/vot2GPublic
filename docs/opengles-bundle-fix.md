# The OpenGLES bundle fix (UIAccessibility, iPhone OS 3.1.3)

On Stephen's iPhone 3G (3.1.3, December 2026) SpringBoard crashed when Voice Control finished a recognition, also
with VoiceOver off. The crash reports put it in UIAccessibility's NSBundle hook: VoiceServices calls `-[NSBundle load]`
on the result plug-in (VoiceDial or iPod), `-[NSBundleAccessibility(SafeCategory) loadAndReturnError:]` finds no
.axbundle for it and walks every bundle and framework in the process, calling `-bundlePath` on each, and one of them
had an info dictionary pointer into freed or reused memory. The same walk ended four ways (unrecognized selector,
SIGBUS, SIGSEGV at 0x5c004d00, a runaway recursion).

Which bundle, and what freed it, was found on 2026-12-15 with a temporary bundle diagnostic: a logging build of
UIAccessibility, swapped onto the phone over SSH, that recorded each bundle the walk touched and what changed between
walks. From c501769 on it was compiled out of normal builds, and it was removed once the fix below was confirmed on
the phone. In its logs (10:36 and 10:39) the bundle that went bad was OpenGLES.framework's: its CFBundle was fine after
the iPod plug-in loaded and freed by the next hook call, and the walk crashed on it a quarter of a second later, both
times.

Why (read in the shared caches, not on a phone): on the MBX-graphics devices, which are all four VOT2G devices (iPhone
2G and 3G, iPod touch 1st and 2nd generation), Apple's OpenGLES runs `_eagl_init_once` once per process, when the
first GL context is made. When IOKit finds an `AppleMBXDevice` it does
`b = CFBundleGetBundleWithIdentifier("com.apple.opengles")`, `CFBundleCopyResourceURL(b, "MBXGLEngine", "bundle", NULL)`
and `CFRelease(b)`: a release of a bundle Get did not retain (iPhone 3G 3.1.3 cache 0x32354314; the same code in the
iPod touch 1st and 2nd generation 3.1.3 caches and in both 4.2.1 caches). On a stock phone nobody else holds that
CFBundle, so the release only frees a bundle Get made for itself, and Get makes a new one next time. Under VOT2G the
loader's walk calls `-bundlePath` on every framework, and `-[NSBundle _cfBundle]` makes OpenGLES.framework's CFBundle
with `CFBundleCreate` and keeps its only reference. When SpringBoard makes its first GL context later (on the 3G,
Voice Control's waveform), Apple's release frees the CFBundle NSBundle still holds, and the next walk touches it.

The fix (`UIATakeOpenGLESBundleReference` in `src/UIAccessibility/UIAccessibilityLoader.m`): at the start of
`+_accessibilityStartServer`, before its walk and before it installs the NSBundle hook (the only two places the walk
runs, in SpringBoard and in every app), once per process, it calls
`CFBundleCreate(NULL, <the folder /System/Library/Frameworks/OpenGLES.framework>)` and never releases what it gets.
CoreFoundation keeps one CFBundle per bundle folder: `CFBundleCreate` turns the URL into its file-system path, looks
that up in its table of bundles by URL, and returns the one there, retained; a new one is entered in that table and
in the table by identifier (`com.apple.opengles`, from the framework's Info.plist on all five firmwares), and that
identifier table is the first place `CFBundleGetBundleWithIdentifier` looks. So whichever comes first, the fix, NSBundle
or Apple's Get, all three get the same object, and the fix's reference is one more on exactly the object NSBundle holds
and Apple releases. Apple's one release (it runs once per process) then takes the fix's reference instead of NSBundle's.
The graphics stack is not touched. It has no device check: on the four VOT2G devices a check would always match, a
check that failed to match would leave the crash, and anywhere else the fix only keeps one framework bundle (never
unloaded anyway) alive. A second server start in the same process (VoiceOver off and on again) does nothing.

Only 3.1.3 (publish/313, BSI-Legacy and this branch). The 4.2.1 branch's UIAccessibility is Apple's own 4.2.1
framework translated to ARMv6, not this source, so the fix does not reach it; it has the same over-release in its
caches and the same walk, so it needs a fix of its own.

This branch is for the iPod touch 1G and has no Voice Control (the iPod touch 1G has no microphone input). It keeps
the fix all the same: it is part of UIAccessibility's source on all three 3.1.3 branches, and the over-release it
answers is in the iPod touch 1G's 3.1.3 cache too.

Tests: `scripts/vot2g/test_ogl_fix.py` builds a normal and a `--no-ogl-fix` UIAccessibility (or takes them with
`--binary` and `--nofix-binary`). Statically it checks the fix function is there, calls exactly
`OSAtomicCompareAndSwap32Barrier`, `CFURLCreateFromFileSystemRepresentation` (45 bytes, a folder), `CFBundleCreate` and
one `CFRelease`, and that `+_accessibilityStartServer` calls it once, before its first `_loadAXBundleForBundle:didLoad:`,
the walk and the hook; `scripts/m3_static_checks.sh` runs those checks (`--static-only`, standard library only) on every
build. In the Unicorn emulator, with retain-counting stand-ins for CoreFoundation, it checks the counts (a bundle
NSBundle holds goes from 1 to 2 and survives Apple's release; a new one starts at 1), that only the URL is released,
and that a second call does nothing. `scripts/build_m3.sh --uia-only <file> --no-ogl-fix` builds without the fix: byte
for byte the UIAccessibility from before it (SHA-1 4a245c64, Homebrew clang 23).
