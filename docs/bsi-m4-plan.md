# Braille Screen Input milestone 4: contracted braille through liblouis (plan)

Status: a plan only, written on 30 November 2026. Nothing of it is built. The measurements below were
made on a Mac (Apple silicon) in a scratch folder, with liblouis 3.39.0 downloaded for the purpose; no
liblouis code or table is in this repository yet, and nothing ran on a phone. The design that this
milestone builds on is `docs/bsi-design.md`; its section numbers are given as "design, section N".

## 1. Summary

- **liblouis 3.39.0** (released 1 September 2026, the latest). The library is LGPL-2.1-or-later; the
  proposed tables are LGPL-2.1-or-later but one file under LGPL-3.0-or-later (eight files have no header
  and rely on liblouis' own licence). All of it is compatible with VOT2G's GPL-3.0-or-later (section 3.2).
- **It builds for the original iPhone.** A feasibility build made liblouis an armv6 static library with
  this repository's clang, and a small test program linked with the repository's `ld-classic` against the
  iPhone OS 3.1.3 link stubs: every function it imports is exported by 3.1.3's libSystem under its plain
  name, and `scripts/arm_insn_check.py` finds only ARM1176 instructions. It adds about 131 KB of code and
  31 KB of data. It has not run on a phone (section 3.3). One trap was found: modern SDK headers give
  `stat()` and `readdir()` a structure layout that 3.1.3's libSystem may not use, so VOT2G must give
  liblouis its own way to find table files (section 3.3).
- **Tables.** VoiceOver on 3.1.3 speaks 33 languages and has 30 interface languages; iOS 4 is the same,
  and iOS 5, 6 and 7 add Arabic, Irish English and South African English (section 4.1). Of liblouis'
  tables for those languages, 35 are six-dot, current, and back-translate correctly in a measured round
  trip: contracted and uncontracted for 9 languages, uncontracted only for 13, contracted only for Malay
  (section 4.3). Six more need a fix or a decision, and Indonesian has no table at all (section 4.4).
- **Size.** The 35 tables with everything they include are 96 files, 2,313,528 bytes: 2.28 MiB of payload
  tar. The multilingual payload has only about 1.2 MiB to spare under the 512 MiB first-grow limit, so
  the tables cannot go in as they are. Compressed one by one with gzip they are 0.61 MiB of tar, which
  fits with about 0.3 MiB left (section 4.5). `vot` expands a table into the data partition the first time
  it is used, with the phone's own zlib.
- **Behaviour.** Contracted braille is back-translated when a word ends (space, new line, return) or when
  two fingers swipe down; two fingers up cycle through the tables chosen in the new Braille Screen Input
  settings pane. The built-in uncontracted English stays the default and the fallback (section 5).
- **Estimate:** about 10 to 15 working days in eight steps, plus rounds of testing on Stephen's phone
  (section 8). Stephen's open questions are in section 10.

## 2. Stephen's decisions for this milestone (30 November 2026)

In his words, as relayed by iMessage:

- 06:44: "Keep the keyboard method. It works very well, even on this limited hardware, and no UIKit
  framework modifications had to be made. Calibration feels nice and fluid, and I think it's now time to
  start integrating contracted tables. These can be set by your iPhone's language, and a dedicated
  preference pain [pane] can hold the Braille Screen Input settings to add more tables. Also, VOT
  recognizes "pinch" gestures natively, so that could stop BSI." (The pinch is built: design, section
  12.5. The keyboard method is permanent: design, section 11.)
- 06:47: "Just ship contracted and uncontracted tables. No need for the EBAE tables, unless the
  language's code dictates that. I don't know how much space each Braille table takes, but I don't think
  it's very much"
- 06:49: "I think that we could ship all of the tables which match VOT's supported languages list, because
  there are tables for so many, and the tables list needs to be checked against all targeted iOS
  versions, so it keeps the payload nice and neat"
- 06:50: "We also need two finger swipe down to immediately translate the input dots, and two-finger
  swipe up switches between selected Braille tables."
- 06:53 (tested on his phone): "In my current build, swiping up or down with two fingers while BSI is
  active does nothing, so they're free."

## 3. liblouis

### 3.1 Version

liblouis 3.39.0, released on 1 September 2026, the newest release on GitHub on 30 November 2026 (3.38.0
was June, 3.37.0 March; releases come every quarter). The release tarball `liblouis-3.39.0.tar.gz` is
18,064,061 bytes, SHA-256 `629fa8cb0dfd9ad457c5bf47a42f0953b673e62c8ad6b1d03ddc4e2bd20008f1`. Its notes
mention memory-safety fixes and a smaller compiled UEB grade 2 table, both welcome here. The plan pins
this version and its checksum; a newer release is taken only by changing the pin and rerunning the checks
of section 7.

### 3.2 Licences

- **The library** (`liblouis/*.c`): LGPL-2.1-or-later, file by file and in the README ("Liblouis is free
  software licensed under the GNU LGPLv2.1+"). The command-line tools are GPL-3.0-or-later; VOT2G ships
  none of them.
- **The tables** proposed in section 4.3, every file each one includes, 96 files, read one by one:
  - 86 state LGPL-2.1-or-later in their header (20 of them also in a `#-license: LGPLv2.1` line);
  - `pt-pt-g2.ctb` (included by the contracted Portuguese `pt.tbl`) is **LGPL-3.0-or-later** ("either
    version 3 of the License, or (at your option) any later version");
  - `countries.cti` (BRLTTY's, included by many tables) states LGPL-2.1-or-later and then, in an older
    BRLTTY sentence, "the GNU General Public License"; either reading is compatible;
  - 8 files have no licence header of their own: `ar.tbl`, `cs.tbl`, `da-dk-g2.dic`,
    `de-g1-core-patterns.dic`, `es.tbl`, `hi.tbl`, `pl.tbl` and `pt.tbl` (`hr-g1.tbl`, not proposed yet,
    is a ninth). They are distributed as part of liblouis, whose licence is LGPL-2.1-or-later; that is the
    licence the plan relies on for them.
  - No hyphenation dictionary (`hyph_*.dic`, which come from other projects under other licences) is in
    any proposed table's closure.
- **Verdict: compatible.** LGPL-2.1-or-later code may be used under the GPL, version 2 or later, so
  linked into `vot` it is covered by VOT2G's GPL-3.0-or-later; LGPL-3.0-or-later is GPL-3.0 with extra
  permissions. VOT2G already ships no binaries (everything is built on the user's computer), which more
  than meets the source requirements. What VOT2G must do: keep every table's copyright header (so the
  tables are not stripped of their leading comments, section 4.5), ship liblouis' `COPYING.LESSER` and a
  short notice in the payload next to the tables, and say in README.public.md that liblouis is used and
  under which licence. The feasibility build changed no liblouis file; if VOT2G ever patches one, the
  patch is published with the rest of the source, as the LGPL asks.

### 3.3 The feasibility build for armv6 (30 November 2026)

What was done, in a scratch folder, nothing committed:

1. liblouis 3.39.0 was configured and built for the Mac, with 16-bit characters (the default), to measure
   tables (section 3.5) and to generate `liblouis.h`.
2. The nine library sources were compiled with this repository's compiler (`scripts/tool_paths.sh`:
   Homebrew's clang 23.1.6) and the repository's armv6 flags (`--target=armv6-apple-ios3.1.3 -marm -Os
   -fno-stack-protector`), plus `-D_FORTIFY_SOURCE=0`, a four-line `config.h` and, for the C library
   headers, Xcode's iPhoneOS SDK (the repository's own builds use no C library headers at all). They went
   into a static library, `liblouis-armv6.a`.
3. A small test program (compile `en-ueb-g2.ctb`, back-translate four cells) was linked exactly as
   `scripts/build_local.sh` links an executable: `ld-classic -arch armv6 -e _start`, `sdk/crt1.S`, and
   the stubs `sdk/tbd/usr/lib/libSystem.B.tbd` and `libgcc_s.1.tbd`.

Results:

- The test is a `Mach-O executable arm_v6` linking only `/usr/lib/libSystem.B.dylib` and
  `libgcc_s.1.dylib`. Everything it imports is in 3.1.3's libSystem under its plain name (the stubs were
  checked for each): `calloc closedir exit fclose fflush fgetc fopen fprintf fputc free getenv malloc
  memcmp memcpy memmove memset opendir printf putchar puts readdir realloc snprintf sprintf stat
  strcasecmp strcat strcmp strcpy strdup strlen strncasecmp strncat vfprintf vsnprintf __stderrp
  __tolower`, and `dyld_stub_binder`, which `vot` imports too.
- `scripts/arm_insn_check.py` on the test: 19,902 words, "non-pool `<unknown>` 0; ARMv7-only 0;
  NEON/d16-d31 0", so only ARM1176 instructions.
- Size of the library's objects for armv6: 131,632 bytes of code and constants (`__TEXT`), 31,098 bytes
  of data; `compileTranslationTable.o` alone is 54 KB of code and `lou_translateString.o` 40 KB.
- **The trap: `stat()` and `readdir()`.** Xcode's current iPhoneOS SDK declares that iOS has only 64-bit
  inode numbers (`__DARWIN_ONLY_64_BIT_INO_T 1` in `sys/cdefs.h`), so it lays out `struct stat` and
  `struct dirent` the 64-bit way and still calls the plain `_stat` and `_readdir`. 3.1.3's libSystem has
  only those plain names, with no `stat64` and no `$INODE64` versions, so it may well fill the older
  layout, in which `st_mode` is at another offset. That was not settled here (the two calls to `stat` in
  the decompiled 3GS code in `analysis/ghidra` never read `st_mode`). liblouis uses `stat()` only to check
  that a table file exists and is not a folder, and `opendir`/`readdir` only to list tables
  (`lou_listTables`, `lou_findTable`). So VOT2G will
  (a) give liblouis its own table resolver (`lou_registerTableResolver`), which knows the files in the
  payload and never calls `stat()`, and (b) never call the listing functions. Then neither is ever
  called at run time, whatever the layout.
- **Headers for the real build.** The repository builds on Linux too, where there is no iPhoneOS SDK. So
  the real build gets VOT2G's own minimal C library headers for liblouis (a dozen small files declaring
  the 34 functions liblouis imports, which are the list above without the test's own `printf`, `putchar`
  and `puts`, with `FILE` as an opaque type, and `struct stat` and `struct dirent` only as needed to
  compile), in the style of `src/include/vo2g_system.h`, and a check that liblouis' imports are still
  exactly that list.
- **Not done:** running it. There is no armv6 emulator set up for programs that call the C library (the
  repository's Unicorn harness runs `voiced`'s engine without an operating system). The first step of
  section 8 is to run the test on Stephen's phone.

### 3.4 How a table is compiled and loaded at run time

liblouis has no precompiled table format. The first time a table is used (`lou_getTable`, or the first
translation with it), liblouis reads the table file and every file it includes, as text, and builds the
compiled table in one block of memory (rules and hash tables, addressed by offsets) plus a small display
table. It keeps compiled tables in a cache inside the process until `lou_free()`. So:

- `vot` compiles a table once per process (once after each respring) and keeps it while it is in use;
  only the current table is kept, and `lou_free()` drops it when the table changes.
- Table files are found through VOT2G's resolver (section 3.3): it maps a name such as `en-ueb-g2.ctb`
  to the expanded file in the data partition (section 4.5).
- Compiling is pure computation on `vot`'s side; liblouis is not thread-safe, so whichever thread
  compiles must be the only one using liblouis until it is done (section 5.1).

### 3.5 Memory and CPU on a 128 MB, 412 MHz iPhone 2G

Measured on the Mac with the 16-bit build (`compile` is the first `lou_getTable`, `compiled` the size of
liblouis' compiled table, `word` one back-translation of the first word of a sentence):

- English UEB grade 2: compile 9.6 ms, compiled 596,889 bytes (629 KB of heap), word about 0.3 µs.
  Grade 1: 5.3 ms, 183,303 bytes.
- French grade 2: 11.2 ms, 595,539 bytes. Danish grade 2: 9.8 ms, 515,025 bytes. Norwegian level 3:
  8.9 ms, 595,566 bytes. Most uncontracted tables: 2 to 8 ms, 128 to 260 KB.
- The heavy ones: Hungarian grade 2, 71.6 ms, 1,208,277 bytes, and 345 µs to back-translate a word (its
  exception dictionaries); Hungarian grade 1, 57.5 ms, 1,077,057 bytes, 61 µs a word.

On the 2G (estimates, not measured): its ARM1176 at 412 MHz is very roughly 60 to 200 times slower than
one core of the Mac for this kind of work, with no second-level cache and slow memory. So compiling UEB
grade 2 would take about 0.6 to 2 seconds, Hungarian grade 2 about 4 to 15 seconds, and back-translating
a word well under a millisecond for most tables (UEB grade 2: about 20 to 60 µs; Italian, the slowest of
the small ones at 38 µs on the Mac, 2 to 8 ms; Hungarian grade 2: 20 to 70 ms). Memory: one compiled table at a time, at most about 1.2 MB
(Hungarian), 0.6 MB for UEB grade 2, out of 128 MB. The compiled table holds 32-bit offsets, not
pointers, so its size should be close on armv6. These are why the plan compiles a table when Braille
Screen Input comes on, off the main thread, with something said while it works (section 5.1), and why the
first step of section 8 measures it on the phone.

## 4. Tables

### 4.1 VoiceOver's languages on each targeted iOS version

The Braille Screen Input core is meant for 3.1.3 on the original iPhone and the 3GS first, and later the
3GS up to 6.1.6 and the iPhone 4 up to 7.1.2 (design, section 11, milestone 5). What VoiceOver speaks on
each, from Apple's own pages as saved by the Internet Archive (read on 30 November 2026, paraphrased
here; no Apple text is copied; firmware for iOS 4 to 7 was not opened):

- **iPhone OS 3.1.3: 33 languages.** Apple's support article HT3562 (Internet Archive copy of 10 August
  2010) lists the languages VoiceOver supports: Chinese (Cantonese), Chinese (China),
  Chinese (Taiwan), Czech, Danish, Dutch, English (Australia), English (Britain), English (United
  States), Finnish, Flemish (Belgian Dutch), French (Canadian), French (France), German, Greek, Hindi,
  Hungarian, Indonesian, Italian, Japanese, Korean, Norwegian, Polish, Portuguese (Brazil), Portuguese
  (Portugal), Romanian, Russian, Slovak, Spanish (Mexico), Spanish (Spain), Swedish, Thai and Turkish.
  That is exactly the 33 voices of the 3GS firmware (README.public.md). The 3GS's VoiceOver also has 30
  interface languages, among them five with no voice: Arabic, Croatian, Hebrew, Malay and Ukrainian.
- **iOS 4: the same 33.** HT3562's later copies (2010 to 2014, the iPhone 4 among its devices) keep the
  same list.
- **iOS 5 and 6: 36.** Apple's accessibility page changed on 12 October 2011, the day iOS 5 came out: it
  now gave VoiceOver's built-in voices 36 languages, newly naming Arabic, Irish English and South African
  English (copies of 12, 14 and 20 October 2011 and 16 June 2012, then for iOS 6 of 11 October 2012,
  1 March and 6 June 2013, all with the same list).
- **iOS 7: the same 36.** Apple's VoiceOver page (copy of 18 September 2013, iOS 7's release day) lists
  36 languages again, Irish and South African English and Arabic among them.
- **So the list grows once in the targeted range:** Arabic, Irish English and South African English from
  iOS 5. Nothing is removed. Arabic already gets tables here (its 3.1.3 interface language); Ireland and
  South Africa use Unified English Braille (as far as is known here, section 4.2), so they take the English
  tables. No other table is needed for
  any targeted version. (A Hebrew voice came only with iOS 8, outside the range, by a secondary source.)
- **Not verified:** each point release (4.2, 4.3, 5.1, 6.1, 7.1) separately; the voice folders in the
  firmware of iOS 4 to 7; and whether the 3GS on iOS 5 and 6 had all 36 voices (one report says the new
  voices downloaded after the update).

### 4.2 How the tables were chosen

For each of those languages, every liblouis table that is:

- **literary and six-dot.** Braille Screen Input types six-dot cells, and the 2G reads at most five
  fingers, so eight-dot and computer-braille tables are left out (`tr-g2.tbl`, Turkish contracted, is
  eight-dot);
- **able to back-translate.** Braille Screen Input turns braille into text, the opposite of what most
  tables are written for. Each candidate was tested: a sentence in its language was translated to braille
  and back on the Mac, and the result compared with the sentence (ignoring capitals). 35 came back
  exactly. Some tables say `#+direction: forward` but came back exactly: Czech and Malay say it is only
  because their tests run forward; Dutch and Finnish give no reason. They are proposed, to be confirmed by
  readers of those languages;
- **current.** EBAE and the older British code are left out (Stephen: "No need for the EBAE tables,
  unless the language's code dictates that"; the English-speaking countries of these voices, the United
  States, the United Kingdom, Australia, Ireland and South Africa, have all adopted UEB, as far as is
  known here; not checked again for this plan). So are the 1993 Danish tables and the "detailed"
  variants where a plain current table exists (Swedish, Russian, Ukrainian). German is the other way
  round: its plain uncontracted table is forward-only and leaves capitals out, so the detailed ones are
  proposed.

### 4.3 The tables, language by language

Sizes are the table with every file it includes, in bytes, then gzip-compressed; a file shared with
another table counts in both here, but once in the total of section 4.5. "Round trip" is section 4.2's
test.

**Contracted and uncontracted (9 languages):**

- English (US, UK, Australia; Ireland and South Africa from iOS 5): `en-ueb-g1.ctb` 89,297 (24,532 gzip);
  contracted `en-ueb-g2.ctb` 238,925 (56,024). Both exact.
- Arabic: `ar.tbl` 87,144 (24,477); contracted `ar-ar-g2.ctb` 76,337 (20,667). Both exact.
- Danish: `da-dk-g16.ctb` 73,088 (17,001); contracted `da-dk-g26.ctb` 159,135 (47,255). Both exact.
- French (France, Canada): `fr-bfu-comp6.utb` 77,074 (21,397); contracted `fr-bfu-g2.ctb` 221,464
  (56,888). Both exact.
- German: `de-g0-detailed.utb` 79,332 (22,756); partly contracted `de-g1-detailed.ctb` 121,018 (39,373).
  Both exact. **German contracted braille (Kurzschrift, `de-g2.ctb`) cannot be used:** it is forward-only
  and came back 17 % right.
- Hungarian: `hu-hu-g1.ctb` 638,268 (134,240); contracted `hu-hu-g2.ctb` 688,935 (146,301). Both exact.
  The largest and slowest (section 3.5).
- Norwegian: `no-no-g0.utb` 125,573 (28,045); contracted levels 1, 2 and 3: `no-no-g1.ctb` 132,689
  (30,466), `no-no-g2.ctb` 149,463 (34,802), `no-no-g3.ctb` 279,089 (55,787). All exact.
- Portuguese (Portugal, Brazil): `pt-pt-g1.utb` 152,413 (36,075); contracted `pt.tbl` 174,601 (41,961).
  Both exact.
- Swedish: `sv-g0.utb` 70,631 (17,385); partly contracted `sv-g1.ctb` 75,268 (19,672); contracted
  `sv-g2.ctb` 81,331 (21,766). All exact.

(Nine languages, 21 tables.)

**Uncontracted only (13 languages), because liblouis has no contracted table that back-translates:**

- Czech `cs.tbl` 59,186 (11,463); Dutch (the Netherlands' table, proposed for Belgium too, to be
  confirmed) `nl-NL-g0.utb` 79,450 (19,809);
  Finnish `fi.utb` 45,123 (10,415); Greek `el.ctb` 61,166 (12,679); Hindi `hi.tbl` 62,273 (15,945);
  Italian `it-it-comp6.utb` 45,174 (10,024); Polish `pl.tbl` 64,657 (16,271); Romanian `ro-g0.utb`
  81,761 (23,688); Russian `ru-litbrl.ctb` 102,782 (26,076); Slovak `sk-g1.ctb` 108,512 (17,166);
  Spanish (Spain, Mexico) `es.tbl` 48,865 (9,874); Turkish `tr-g1.ctb` 96,656 (26,676); Ukrainian
  `uk.utb` 106,291 (27,496). All exact. (Russian's partly contracted `ru-ru-g1.ctb` came back 12 %
  right and Spanish's `es-g2.ctb` 19 %; both are forward-only.)

**Contracted only:** Malay `ms-my-g2.ctb` 234,714 (55,254), exact; liblouis has no uncontracted Malay.

### 4.4 Languages with no usable table yet

- **Indonesian** (a 3.1.3 voice): liblouis 3.39.0 has no Indonesian table at all.
- **Japanese:** the one six-dot table, `ja-rokutenkanji.utb` (kanji braille), needs liblouis built with
  32-bit characters, which would enlarge every compiled table; the others are eight-dot. Japanese kana
  braille has no liblouis literary table.
- **Chinese** (China, Taiwan, Hong Kong): Chinese braille spells sounds, so turning it back into
  characters is a guess between words that sound alike: the best table came back 57 % right
  (`zhcn-g2.ctb`), Hong Kong's 50 %, Taiwan's 0 %. And through the keyboard (the method for good) a Chinese
  character cannot be typed: 3.1.3's Chinese keyboards type pinyin or handwriting and choose characters
  from a list. This needs its own design.
- **Korean:** `ko-g1.ctb` came back 75 % right (some syllables come back as Latin letters), the contracted
  ones are forward-only, and the Korean keyboard builds syllables from letter keys, so the adapter would
  have to type a syllable's letters rather than the syllable. Its own design too.
- **Hebrew** (an interface language only, until iOS 8): `he-IL.utb` came back 18 % right.
- **Croatian** (an interface language only): `hr-g1.tbl` came back 91 % right; every č came back as "1".
  A small fix, to send upstream.
- **Thai:** `th-g0.utb` came back exact for one sentence, but its own header says it back-translates
  eight-dot braille, not six-dot, and in a second sentence ศ came back as ส (two letters on one cell).
  Thai's partly and fully contracted tables came back 8 and 0 % right.

For these, Braille Screen Input stays as it is today (the built-in uncontracted English) until each has a
table that works; section 10 asks Stephen.

### 4.5 Total, and the payload budget

- **The 35 tables of section 4.3:** 96 files, 2,313,528 bytes, which is 2,387,968 bytes (2.28 MiB) of
  payload tar counted as `scripts/vot2g/payload.py` counts it (each file a 512-byte header and whole
  512-byte blocks). With the leading comments kept and every later comment line removed it is still 2.20
  MiB: tables are mostly rules. gzip-compressed one by one: 566,003 bytes, 640,000 bytes (0.61 MiB) of
  tar. English alone: 9 files, 0.23 MiB of tar, 0.06 MiB compressed. Section 4.4's six tables would add
  about 0.3 MiB compressed (the 41 together: 0.90 MiB).
- **The budget.** With the latest Legacy iOS Kit, the VOT2G tar must stay at or under 49 MiB, 51,380,224
  bytes, or the first grow passes 512 MiB (docs/touchtyping-plan.md section 6; README.public.md, "There
  is one hard limit"). `payload.py report` on this checkout, all languages and voices, the staged `vot`
  without options: 50,122,752 bytes (47.80 MiB). That leaves 1,257,472 bytes (1.20 MiB).
- **What milestone 4 would add (estimate):** `vot` with Braille Screen Input, 37,280 bytes more than
  without (design, section 12.5; the measured payload has a `vot` without options); liblouis and its
  adapter in `vot` about 0.18 to 0.23 MB (section 3.3, rounded up to the 16 KiB segments `vot` uses); the
  settings pane about 0.02 MB; the tables 0.61 MiB compressed. In all about 0.9 MiB: the tar would be
  about 48.7 MiB, under 49 MiB with about 0.3 MiB left. **Uncompressed, the tables would put it about
  1.35 MiB over.**
- **So the plan:** the payload carries each table file gzip-compressed, in
  `/System/Library/VOT2G/BrailleTables/` (with liblouis' licence and a notice). The first time a table is
  used, `vot` expands it and its includes into `/var/mobile/Library/VOT2G/BrailleTables/` on the data
  partition (at most 2.3 MB for every table), with the phone's own zlib (`/usr/lib/libz.1.dylib`, zlib
  1.2.3, whose `gzopen` and `gzread` are in the 3.1.3 stubs), loaded with `dlopen`, so `vot` links no new
  library and `check_vot.sh`'s linked-library check is unchanged. The files are checked against the sizes
  and SHA-256 recorded in the payload before liblouis reads them.
- **And a filter,** as for voices: `payload.py --braille-tables all|English,French,...`, by default the
  languages the payload already carries (`--lproj`, `--tts`), so an English-only payload has the English
  tables only. After this milestone the multilingual payload is close to the limit; that is the place to
  say so.

## 5. Behaviour

### 5.1 Three ways of turning braille into text

- **The built-in uncontracted English (UEB grade 1, `bsi/src/bsi_ueb1.c`)** stays the default and the
  fallback, as Stephen decided (design, section 3, decision 7: "Start with uncontracted, since it's a
  1-to-1 input method"). It is used when the table is uncontracted English, when contracted braille is
  off, and whenever liblouis cannot be used: the table is missing or fails to compile, memory runs out, or
  the language has no table (section 4.4). Then Braille Screen Input says once "contracted braille not
  available" (or "no braille table for this language") and goes on in uncontracted English.
- **A liblouis uncontracted table** (any other language): after each cell the current word's cells are
  back-translated again and only the difference is typed (normally one more character), so it keeps the
  one-to-one feel: each character is spoken and typed as the fingers lift.
- **A liblouis contracted table:** the cells of a word wait, and are back-translated together when the
  word ends (section 5.2). The core reports cells and gestures without translating them (a setting of the
  core, `translate`, off: core version 0.3), and a new piece of the adapter keeps the word's cells.
- The table is compiled when Braille Screen Input comes on (or the table changes), on a background thread
  of `vot`, with nothing else using liblouis meanwhile, while a short "loading braille table" is said;
  cells typed meanwhile wait and are translated when it is ready. A table that took more than a few
  seconds on the 2G (Hungarian, by the estimate of section 3.5) is kept compiled while `vot` runs.

### 5.2 Back-translation at the end of a word

- A word ends with a space (one finger right), a new line (two fingers right), a return (three fingers
  up), or "translate now" (two fingers down, section 5.6). Then its cells are back-translated in one go and
  the text is typed through the keyboard, followed by the space, line break or return that ended it.
- **Punctuation** is part of the word, not its end. In contracted braille a cell can be a punctuation mark
  at the end of a word and a contraction inside one (in UEB, dots 2 is a comma or "ea", dots 2-5-6 a full
  stop or "dd"), so it cannot be decided one cell at a time. liblouis decides it from the whole word when
  it ends. So "hello." is typed when the space after it comes.
- When Braille Screen Input goes off by a pinch or the rotor, the cells waiting are translated and typed
  first, so nothing typed is lost. After Home or the lock button (the field is going away) they are
  dropped.

### 5.3 What is said while typing contracted braille

- Each cell as the fingers lift: what it means on its own, back-translated alone (dots 1-2-5 "h", dots
  2-3-4-6 "the"), or its dots when it means nothing on its own ("dots 6"). Proposed; Stephen may prefer the
  dots always (section 10).
- At the end of the word: the word as typed ("knowledge"), then "space" or "new line" as today.
- In a password field nothing of this is said, as in design, section 12.4.

### 5.4 Capital and number indicators

- In contracted braille they are cells like any other and liblouis applies them when the word is
  back-translated (UEB: 6 capital, 6-6 capital word, 3-4-5-6 number).
- Speech: for UEB tables, the names the core already has ("capital", "capital word", "number"); for other
  tables, an indicator should back-translate to nothing on its own (to be checked per table), so it is said
  as its dots (French capital: "dots 4 6"). Per-table names can come later.
- Uncontracted English keeps the core's own handling (design, section 8).

### 5.5 Delete

- While a contracted word's cells are waiting, one finger left takes back the last cell and says it;
  delete word drops the waiting cells.
- After the word is typed, one finger left deletes one character of the text, and delete word the
  previous word, as today through the keyboard's delete key.

### 5.6 Gestures (Stephen, 06:50 and 06:53)

- **Two fingers down: translate now.** The waiting cells are back-translated and typed at once, with no
  space; the next cell starts a new word. Only in contracted braille (in uncontracted braille it says
  nothing, as now).
- **Two fingers up: the next table.** The current table becomes the next of the tables chosen in the
  settings pane (section 6), and its name is said ("English, contracted"). Any waiting cells are
  translated with the old table first. With only one table chosen, it says that table's name.
- **No clash.** The core already tells every swipe by its finger count and direction (design, section 7),
  and today it reports two fingers up and down as plain swipes that `vot` ignores; Stephen confirmed on
  his phone that they do nothing while Braille Screen Input is on (06:53). They are not two fingers right
  (new line) or left (delete word), nor three fingers up (return). They cannot be a pinch: both fingers go
  the same way, and a pinch needs them to go different ways (the core's own verdict, design, section
  12.5, check 2). Nor the rotor, which turns. VoiceOver's own two-finger flicks up and down (read from the
  top, read all) are not passed on while Braille Screen Input is on: `-_processGestureEvent:` reads only
  the rotor and the pinch then.
- **As in Apple's guide.** The iOS 12, iOS 14 and current guides all have two fingers down for "translate
  now" (contracted braille), and two fingers up for the next braille table (the iOS 12 guide: the next
  keyboard) (design, section 7; read on 30 November 2026, paraphrased).

### 5.7 Typing the result through the keyboard

The keyboard method is permanent, so every character must be on one of the active keyboard's key planes
(design, section 12.2). That holds for English, and should hold for letters that have their own keys on
the iPhone's keyboards (as generally known, not checked for 3.1.3: Danish and Norwegian æ ø å, Swedish
and Finnish å ä ö, Spanish ñ, Cyrillic on the Russian keyboard). Many languages here need accented
letters that the iPhone keyboard puts in the pop-up of a held key (French é è à ç, Portuguese ã ç, German
ä ö ü, Czech and Slovak č š ž, Polish ś ł ż and others). Today such a character
plays the boundary sound and is not typed. So this milestone also needs the adapter to type a held key's
pop-up letter: hold the base key, find the pop-up's keys through accessibility, lift on the right one.
Whether 3.1.3's pop-up keys can be found that way, and which 3.1.3 keyboard has which letters, are not
known (the 3GS files on this machine have no keyboard layouts). This is the biggest risk of the milestone
(section 9), and the second step of section 8 tests it first.

## 6. Settings: the Braille Screen Input pane

**How the existing panes are built.** VOT2G's `src/AccessibilitySettings` is the 3.1.3 settings bundle,
rewritten: each pane is a `PSListController` subclass (`AccessibilitySettingsController`,
`VoiceOverController`, `ZoomController`, `TripleClickController`) whose rows come from Apple's own
specifier plists in the user's firmware (`loadSpecifiersFromPlistName:`, for example `VoiceOverSettings`),
with getters and setters in the controller; the code already edits a loaded list (with `VO2G_HIDE_ZOOM`,
`AccessibilitySettingsController` takes Zoom's rows out of Apple's list).

**The new pane.**

- **Where:** Settings, General, Accessibility, VoiceOver, then a new row "Braille Screen Input" at the end
  of the VoiceOver pane. That row is added in code by `VoiceOverController` (Apple's plist is not changed
  and not in the repository), only in a build with the option (section 7).
- **Its controller:** `BrailleScreenInputController`, VOT2G's own `PSListController` subclass, with its
  rows built in code (no Apple plist), in VOT2G's own English words (translations later):
  - "Contracted Braille", a switch: off by default (Stephen's decision 7).
  - "Braille Table": "Automatic (iPhone language)", the default, or one of the shipped tables. For a
    language with several contracted levels (Norwegian 1, 2, 3; Swedish partly and fully; German partly),
    which level "contracted" means.
  - "Braille Tables": the list of every shipped table with a check mark each (adding and removing tables).
    The checked ones are the ones two fingers up cycle through (section 5.6), in this order.
  - Nothing for a language without a usable table; when the iPhone language has none, "Automatic" says
    "English (no braille table for this language)".
- **Where the settings live:** in `vot`'s own preference domain, `com.apple.Accessibility`, beside the
  calibration (`BrailleScreenInputCalibration`, design, section 12.2): `BrailleScreenInputContracted`
  (a boolean), `BrailleScreenInputTable` (`automatic` or a table name), `BrailleScreenInputTables` (an
  array of table names), `BrailleScreenInputCurrentTable` (what two fingers up last chose, written by
  `vot`).
- **How `vot` reads them:** through `VOTConfiguration` (`CFPreferencesCopyAppValue`), as the calibration.
  `vot` synchronises that domain only when it starts, so the adapter calls `CFPreferencesAppSynchronize`
  each time Braille Screen Input comes on, and the pane posts a Darwin notification when a setting changes
  so that a change while it is on is taken at once. All the names are C strings turned into strings at
  run time, as the adapter's are, so `vot` gains no CFString (`check_vot.sh`).
- **The iPhone's language:** the first entry of `AppleLanguages` (the global preferences), which is what
  VoiceOver itself follows on 3.1.3 (HT3562 says VoiceOver's language is the one chosen under Settings,
  General, International, Language). The map, by language code: `en` English UEB; `ar`; `da`; `fr`;
  `de`; `hu`; `nb` (and `no`) Norwegian; `pt` and `pt-PT`; `sv`; `cs`; `nl`; `fi`; `el`; `hi`; `it`; `pl`;
  `ro`; `ru`; `sk`; `es`; `tr`; `uk`; `ms`. Every other code: English. The exact codes 3.1.3 writes there
  are to be read on the phone (section 11).

## 7. Build integration

As Touch Typing and SecureCharacter (on its own branch) are added (`VOT2G_TOUCH_TYPING`,
`VOT2G_SECURE_CHARACTER`), and as milestone 2 was (design, section 12.2):

- **A flag:** `VOT2G_BSI_CONTRACTED=1`, only with `VOT2G_BRAILLE_SCREEN_INPUT=1`. Without it `vot` is
  byte-identical to the build without (checked by `scripts/m5/test_typing_mode_builds.sh` with a reference
  directory, as now), and so are AccessibilitySettings and the payload.
- **liblouis' source:** fetched by the bootstrap as the pinned release tarball and checked against its
  SHA-256 (section 3.1), or kept in the repository under `third_party/liblouis/`; Stephen decides
  (section 10). Either way it is built by a new `scripts/m5/build_liblouis.sh` into a static library with
  VOT2G's own C library headers (section 3.3), and linked into `vot` with hidden visibility, so `vot`
  exports nothing new.
- **Checks:** `scripts/arm_insn_check.py` on `vot` (as now); a new check that liblouis imports only the
  functions of section 3.3, each in the 3.1.3 stubs; `check_vot.sh` unchanged for classes, exports and
  linked libraries (zlib is loaded with `dlopen`); AccessibilitySettings' parity check
  (`scripts/m3_static_checks.sh`) gains an explicit list of what the flagged build adds (the one class and
  its methods). That differs from Touch Typing's allow-list in `check_vot.sh`, which admits only what the
  iPad's 3.2 `vot` also has: the pane is VOT2G's own and has no Apple counterpart, so its list says so. And
  a host test that compiles every shipped table and round-trips its sample sentence (section 4.2) with the
  pinned liblouis.
- **The bootstrap:** after "Add Braille Screen Input?" (yes), one more question, "Add contracted braille
  (liblouis tables for VoiceOver's languages, about 0.6 MiB)?", and the option `--braille-contracted
  yes|no`; `scripts/vot2g/components/braillescreeninput.sh` checks the staged `vot` for it and rebuilds
  if not, as it does now.
- **The payload:** a new component in `scripts/vot2g/payload.py`, "liblouis tables", origin liblouis (not
  Apple, not a VOT2G build): the gzip-compressed table files of the chosen languages, liblouis'
  `COPYING.LESSER` and a notice, with the `--braille-tables` filter of section 4.5 and their sizes in
  `payload.py report`. The restore hook's 512 MiB check (`restore_hooks.sh`) already counts the whole tar,
  so it needs no change; `scripts/vot2g/test_restore_hooks.sh` and `measure_partition.sh` are run again.

## 8. Steps, sizes and time

Each step ends with its host tests and, from step 3 on, a build for Stephen to try. Days are working
days for the code and its tests, not counting waiting for phone results.

1. **Measure on the phone (half a day to prepare).** The feasibility test of section 3.3, extended to time
   compiling UEB grade 2, French grade 2 and Hungarian grade 2 and back-translating 100 words, run on
   Stephen's 2G. It settles section 3.5's estimates, and with them the background compile of section 5.1.
2. **Accented letters through the keyboard (1 to 2 days).** The pop-up keys of section 5.7, in
   uncontracted braille first (the built-in table gains nothing; the test is French or German through a
   liblouis table, or a debug command). If 3.1.3's pop-ups cannot be reached, the languages that need them
   are limited to the letters on their keys, and Stephen decides what that means for them.
3. **liblouis in the build (1 to 2 days).** `build_liblouis.sh`, VOT2G's C library headers, the import
   check, the table resolver; liblouis linked into a flagged `vot` that does nothing with it yet. `vot`:
   about 0.18 to 0.23 MB more.
4. **The core's raw-cell mode (1 day).** `translate` off (core version 0.3): cells, swipes, delete and
   delete word reported without the built-in table; host tests. Core: a few hundred bytes.
5. **The adapter (2 to 3 days).** Loading and expanding tables, the background compile, the word buffer,
   back-translation at the end of a word and on two fingers down, incremental uncontracted tables, two
   fingers up, the speech of section 5.3, the fallback; host tests on the real core and real liblouis.
6. **The settings pane (2 days).** `BrailleScreenInputController`, the row in the VoiceOver pane, the
   preferences and the notification, the parity check's list. About 10 to 20 KB.
7. **Payload and bootstrap (1 to 2 days).** The tables component and filter, the bootstrap question and
   option, the component script, README.public.md. Payload: about 0.61 MiB of tables with every language,
   0.06 MiB English only.
8. **Phone rounds with Stephen (open-ended).** Contracted English first, then the other languages as
   readers of them can try them.

In all about 10 to 15 days, and about 0.9 MiB more payload with every language (section 4.5).

## 9. Risks

- **Accented letters (section 5.7).** If 3.1.3's pop-up keys cannot be driven, most languages other than
  English can be typed only in part. Highest risk; step 2.
- **Time on the 2G.** If compiling takes several seconds (Hungarian by the estimate), the first use after
  a respring is slow. Mitigations: compile off the main thread, keep it compiled, offer fewer levels.
- **The payload limit.** After this milestone the multilingual payload is about 0.3 MiB from the 49 MiB
  limit with the latest Legacy iOS Kit. Any later addition, or a larger Legacy iOS Kit, pushes users to
  drop voices or tables (`--tts`, `--braille-tables`). The restore check refuses, rather than failing.
- **`stat` and `readdir` (section 3.3).** Kept out of reach by the resolver; the import check would show
  if a new liblouis version started calling something else.
- **Tables marked forward-only** (Czech, Dutch, Finnish, Malay) round-tripped exactly in one sentence each;
  a reader of each language should try them before they are called supported.
- **liblouis' memory safety.** 3.39.0 fixes several memory-safety bugs found in table compiling. Only
  shipped, checked tables are compiled, never one from elsewhere.
- **Back-translation is not perfect.** Even a good table can back-translate a rare word wrongly; Braille
  Screen Input then types what liblouis gives, and the word can be deleted and typed uncontracted.
- **Time to type a word through the keyboard.** A word appears only after its last key is tapped, with
  at least 0.08 s after each key (`kVOTBSITapSettleSeconds` in `VOTBrailleScreenInput.m`) and a little
  more for each shift or plane key, so a long contracted word takes about a second.

## 10. Open questions for Stephen

1. **Compressed tables:** the payload carries the tables gzip-compressed and `vot` expands them into the
   data partition the first time they are used (0.61 MiB in the payload instead of 2.28 MiB, which would not
   fit with every voice). Is that acceptable?
2. **Languages whose contracted table cannot back-translate** (German Kurzschrift, Spanish, Russian, Thai,
   Korean): ship them uncontracted only, as proposed?
3. **Languages with no usable table yet** (Indonesian, Japanese, Chinese, Korean, Hebrew, Croatian, Thai):
   leave them on the built-in uncontracted English for now, as proposed, with Croatian's fix sent to
   liblouis?
4. **What is said while typing contracted braille:** each cell's meaning on its own (proposed), or always
   the dots? And the whole word at its end?
5. **Contracted levels:** for Norwegian (levels 1 to 3), Swedish (partly and fully) and German (only partly
   contracted works), which does "Contracted Braille" mean by default?
6. **Translate now:** the waiting cells become a word of their own and the next cell starts a new word. Is
   that what you want from two fingers down?
7. **The table list for two fingers up:** the checked tables in the pane, in the pane's order, and the
   current one remembered. Should "Automatic (iPhone language)" be one of the entries?
8. **liblouis' source:** fetched by the bootstrap and checked against its SHA-256, or kept in the
   repository?
9. **Accented letters:** if 3.1.3's pop-up keys turn out to be unreachable, is a language limited to the
   letters on its keyboard still worth shipping?
10. **Tables in the payload by default:** every language's, or only those of the languages the payload
    carries (`--lproj`, `--tts`), as proposed?

## 11. Not verified

- Nothing of this milestone has run on a phone, the feasibility test included.
- The 2G's speed and memory for liblouis (section 3.5 gives estimates from the Mac).
- Which `struct stat` and `struct dirent` layouts 3.1.3's libSystem uses (avoided, section 3.3).
- VoiceOver's language list for each point release of iOS 4 to 7 and from their firmware (section 4.1).
- The round trips are one sentence per table, chosen and checked by a non-native writer; readers of each
  language must confirm.
- Which letters each 3.1.3 keyboard has, whether its pop-up keys can be reached through accessibility, and
  the language codes 3.1.3 writes in `AppleLanguages`.
- The settings pane's look and behaviour on 3.1.3's Preferences framework (only its pattern is known
  from the existing panes).

## 12. How the measurements were made

In a scratch folder outside the repository, deleted afterwards; none of it is committed:

- the liblouis 3.39.0 release tarball, its checksum, and a host build (`configure --disable-shared
  --without-yaml`, 16-bit characters);
- a survey of every table's metadata (`#+language`, `#+type`, `#+contraction`, `#+grade`, `#+dots`,
  `#+direction`) and of the files each one includes, with their sizes and licence statements;
- a host program that compiled each candidate table (time, compiled size from the table's own header,
  heap growth), translated a sample sentence to braille and back, and compared the result;
- the sizes as `payload.py` counts tar bytes, raw, without comments, and gzip-compressed one by one;
- the armv6 static library and test of section 3.3, checked with `nm`, `lipo`, `otool` and
  `scripts/arm_insn_check.py`;
- Apple's pages of section 4.1, read in the Internet Archive.
