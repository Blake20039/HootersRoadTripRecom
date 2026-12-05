/*
 * Hooters Road Trip widescreen / ultrawide.
 *
 * On PSX widescreen is owned by the title's mod catalog: the runtime keeps the
 * original 4:3 view unless a trusted plugin asks for a wider one. This plugin
 * backs the "hrt.enhancement.widescreen" package
 * (mods/preloaded/packages/hrt.enhancement.widescreen) and selects the view the
 * player picked in the Mods page:
 *
 *   16:9, 21:9, 32:9  a fixed aspect; the window opens at that shape
 *   fit               follows the window from 4:3 up, with no upper limit
 *
 * The runtime's native-wide renderer draws the extra columns; BIOS, FMV and
 * full-screen 2D frames keep their 4:3 pillarbox. The choice applies from the
 * next start (the launcher restarts the session when it changes).
 */
#include "mod_plugins.h"

#include <string.h>

#define HRT_WS_PACKAGE "hrt.enhancement.widescreen"
#define HRT_WS_FEATURE "widescreen"

static void hrt_widescreen_activate(void) {
    char aspect[16] = "";
    if (!psx_mod_option_value(HRT_WS_PACKAGE, HRT_WS_FEATURE, "aspect",
                              aspect, sizeof aspect) || !aspect[0])
        strcpy(aspect, "21:9");

    if (strcmp(aspect, "fit") == 0) {
        /* Open at 16:9, then follow every resize with no upper limit. */
        (void)psx_mod_set_fixed_display_aspect(16, 9);
        (void)psx_mod_set_adaptive_display_aspect(0, 0);
    } else if (strcmp(aspect, "16:9") == 0) {
        (void)psx_mod_set_fixed_display_aspect(16, 9);
    } else if (strcmp(aspect, "32:9") == 0) {
        (void)psx_mod_set_fixed_display_aspect(32, 9);
    } else {
        /* 21:9 and any unknown value. The 64:27 (2.370) panel shape most
         * "21:9" monitors use is close enough that the runtime's present
         * scaling absorbs the difference. */
        (void)psx_mod_set_fixed_display_aspect(21, 9);
    }
}

PSX_MOD_CONSTRUCTOR(hrt_register_widescreen_plugin) {
    (void)psx_mod_register_activation_plugin("hrt.widescreen",
                                             hrt_widescreen_activate);
}
