/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: which of an element's texts the rotor's Characters and Words walk.
 *
 * Reading by character or by word does not walk what VoiceOver speaks: it walks the text
 * -[VOTScrubberManager _createScrubberAttributeStringForElement:] hands the scrubber, one string per
 * element. On the 3GS (3.1.3 vot 0x10f94) that string is the trimmed label alone whenever the element
 * has a label and is not a text field; the value is used only for a text field or an element with no
 * label. So on every Settings row that shows a title and a value or detail (About's "Model", "Version",
 * Wi-Fi's networks, General's "Auto-Lock", ...) VoiceOver speaks the title and then the value,
 * but Characters and Words stop at the end of the title. That is the 3GS's own
 * behaviour, faithfully ported; VOT2G deviates from it on purpose and walks the label, one space, then
 * the value, the same two texts and order -[VOTElement addTextualInformationToRequest:options:] speaks
 * (which also leaves the value out for a header, so it is left out here too).
 *
 * This is the pure decision, shared with the host test (src/tests/test_scrubbertext.c). */
#ifndef VOT_SCRUBBER_TEXT_H
#define VOT_SCRUBBER_TEXT_H

enum {
    kVOTScrubberTextLabel = 0,          /* the label (" " or "__SKIP__" when it is empty), as on the 3GS */
    kVOTScrubberTextValue = 1,          /* the value alone, as on the 3GS */
    kVOTScrubberTextLabelAndValue = 2   /* VOT2G: the label, " ", the value */
};

/* labelLength: the trimmed label's length. valueLength: the value's length (trimmed for the
 * label-and-value case: a value of only whitespace adds nothing). */
static inline int VOTScrubberTextComposition(unsigned long labelLength, unsigned long valueLength,
                                             int isTextEntry, int isHeader) {
    if (valueLength == 0) {
        return kVOTScrubberTextLabel;
    }
    if (isTextEntry || labelLength == 0) {
        return kVOTScrubberTextValue;
    }
    /* The 3GS returns kVOTScrubberTextLabel here. */
    return isHeader ? kVOTScrubberTextLabel : kVOTScrubberTextLabelAndValue;
}

#endif /* VOT_SCRUBBER_TEXT_H */
