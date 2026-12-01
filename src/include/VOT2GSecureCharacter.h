/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: SecureCharacter, the iPad's iPhone OS 3.2 sound for typing into a secure (password) field,
 * built only with VOT2G_SECURE_CHARACTER=1 (scripts/m5/build_vot.sh, scripts/m5/build_uikit_ax.sh).
 * Without it, vot and UIKit.axbundle stay the exact 3GS 3.1.3 port, which speaks every character
 * typed into a password field.
 *
 * Behaviour, as the iPad's 3.2 VoiceOver does it (docs/securecharacter-plan.md has the evidence):
 *   - UIKit.axbundle: when UIKit's keyboard inserts or deletes text (-[UIKeyboardImpl
 *     callShouldInsertText:] / -callShouldDelete answered YES) and the keyboard's text input traits
 *     are secure, it posts UIAccessibilityAnnouncementNotification with the secure text entry sound
 *     announcement below;
 *   - vot plays Sounds/SecureCharacter.aiff for that announcement, and speaks nothing for a change
 *     to a secure text field (first responder with the secure text field trait);
 *   - 3.1.3 echoes a typed key when vot sees it pressed (-_handleSimulatedPress:), where 3.2 does not.
 *     So in a secure field VOT2G's vot does not speak a pressed key that types a character. Buttons
 *     and the keys that type none (shift, delete, return, ...; VOTTouchTyping.h's control keys) are
 *     still spoken, as the iPad speaks its button keys. This adaptation is VOT2G's.
 *
 * iPhone OS 3.2's AXRuntime exports kAXAnnouncementTypeSecureTextEntrySound; 3.1.3's has no such
 * constant, so UIKit.axbundle and vot each make a CFString of the value below, the one 3.2's
 * AXRuntime gives it (scripts/m5/securecharacter_allow_*_resolved.txt record it). Nothing is
 * exported. The sound is Apple's: scripts/vot2g/payload.py takes it from the user's own iPad firmware.
 *
 * The helpers are vot's pure decisions, shared with the host test (src/tests/test_securecharacter.c). */
#ifndef VOT2G_SECURE_CHARACTER_H
#define VOT2G_SECURE_CHARACTER_H

/* The value of iPhone OS 3.2's kAXAnnouncementTypeSecureTextEntrySound. */
#define VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND "AXAnnouncementTypeSecureTextEntrySound"
/* What vot plays for it, relative to VoiceOverTouch.app (the iPad's 3.2 vot uses the same path). */
#define VOT2G_SECURE_CHARACTER_SOUND "Sounds/SecureCharacter.aiff"

/* -[VOTElementManager _handleValueChangedNotification:]: 1 when nothing is to be spoken for the change,
 * because the first responder is a secure text field (3.2 returns at once then). */
static inline int VOT2GSecureCharacterIgnoresValueChange(int responderIsSecure) {
    return responderIsSecure != 0;
}

/* -[VOTElementManager _handleSimulatedPress:], for a keyboard key that typing feedback would speak:
 * 1 when the key stays silent, because the first responder is a secure text field and the key types a
 * character (neither a button nor a control key). */
static inline int VOT2GSecureCharacterKeyIsSilent(int responderIsSecure, int isButton, int isControlKey) {
    return responderIsSecure != 0 && isButton == 0 && isControlKey == 0;
}

#endif
