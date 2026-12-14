/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: host test of src/VoiceOverTouch/VOTScrubberText.h, the decision of which texts of an
 * element the rotor's Characters and Words walk. It runs on the build machine, not on the phone:
 * scripts/m5/test_scrubbertext.sh compiles it with the host compiler and runs it. Each row below is
 * a kind of element (the labels and values are illustrative, not read from a phone); the expected
 * text is what -[VOTScrubberManager _createScrubberAttributeStringForElement:] builds from the
 * decision (the 3GS's label-only result is noted where VOT2G differs).
 * Prints PASS/FAIL lines and "test_scrubbertext: fails=N"; the exit status is N. */
#include <stdio.h>
#include <string.h>
#include "../VoiceOverTouch/VOTScrubberText.h"

static int fails = 0;

/* The trimmed length, as -stringByTrimmingCharactersInSet: whitespaceAndNewline gives it. */
static unsigned long trimmed_length(const char *s) {
    const char *end = s + strlen(s);
    while (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r') s++;
    while (end > s && (end[-1] == ' ' || end[-1] == '\t' || end[-1] == '\n' || end[-1] == '\r')) end--;
    return (unsigned long)(end - s);
}

/* The scrubber text the manager builds for one element (label and value already trimmed where the
 * manager trims them; the rows here have no outer whitespace except where a row tests it). */
static void build(char *out, size_t size, const char *label, const char *value, int textEntry, int header,
                  int spacer, int noTraits) {
    unsigned long labelLength = trimmed_length(label);
    unsigned long rawValueLength = strlen(value);
    int isTextEntry = rawValueLength != 0 && textEntry;
    unsigned long valueLength = rawValueLength;
    if (rawValueLength != 0 && !isTextEntry && labelLength != 0) {
        valueLength = trimmed_length(value);
    }
    const char *shownLabel = label;
    if (labelLength == 0) {
        shownLabel = (rawValueLength == 0 && (noTraits || spacer)) ? "__SKIP__" : " ";
    }
    switch (VOTScrubberTextComposition(labelLength, valueLength, isTextEntry, header)) {
        case kVOTScrubberTextValue:
            snprintf(out, size, "%s", value);
            break;
        case kVOTScrubberTextLabelAndValue: {
            const char *v = value;
            while (*v == ' ') v++;
            snprintf(out, size, "%s %.*s", shownLabel, (int)valueLength, v);
            break;
        }
        default:
            snprintf(out, size, "%s", shownLabel);
            break;
    }
}

static void row(const char *what, const char *label, const char *value, int textEntry, int header, int spacer,
                int noTraits, const char *want) {
    char got[256];
    build(got, sizeof got, label, value, textEntry, header, spacer, noTraits);
    int ok = strcmp(got, want) == 0;
    printf("%s %s: \"%s\"", ok ? "PASS" : "FAIL", what, got);
    if (!ok) {
        printf(" (want \"%s\")", want);
        fails++;
    }
    printf("\n");
}

int main(void) {
    /* Settings rows with a title and a value or detail: VOT2G walks both (the 3GS: the title only). */
    row("About: Model row (title + value)", "Model", "MB046LL", 0, 0, 0, 0, "Model MB046LL");
    row("About: Version row", "Version", "3.1.3 (7E18)", 0, 0, 0, 0, "Version 3.1.3 (7E18)");
    row("Settings root: Wi-Fi row (title + current network)", "Wi-Fi", "HomeNet", 0, 0, 0, 0, "Wi-Fi HomeNet");
    row("Wi-Fi pane: Wi-Fi switch row (title + on/off value)", "Wi-Fi", "On", 0, 0, 0, 0, "Wi-Fi On");
    row("General: Auto-Lock row (title + detail)", "Auto-Lock", "1 Minute", 0, 0, 0, 0, "Auto-Lock 1 Minute");
    row("Usage: value with outer whitespace is trimmed", "Since Last Full Charge", "  2 Hours\n", 0, 0, 0, 0,
        "Since Last Full Charge 2 Hours");
    row("whitespace-only value adds nothing", "Network", "   ", 0, 0, 0, 0, "Network");

    /* Unchanged from the 3GS. */
    row("title-only row (no value)", "Wi-Fi Networks", "", 0, 0, 0, 0, "Wi-Fi Networks");
    row("text field with a label: its value", "Name", "Stephen's iPhone", 1, 0, 0, 0, "Stephen's iPhone");
    row("empty text field: its label", "Password", "", 1, 0, 0, 0, "Password");
    row("value-only element: its value", "", "42%", 0, 0, 0, 0, "42%");
    row("header with a value: label only, as VoiceOver speaks it", "Section Header", "Detail", 0, 1, 0, 0,
        "Section Header");
    row("empty spacer: skipped", "", "", 0, 0, 1, 0, "__SKIP__");
    row("empty element without traits: skipped", "", "", 0, 0, 0, 1, "__SKIP__");
    row("empty element with traits: one space", "", "", 0, 0, 0, 0, " ");

    printf("test_scrubbertext: fails=%d\n", fails);
    return fails;
}
