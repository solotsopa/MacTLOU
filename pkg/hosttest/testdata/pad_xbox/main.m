// SPDX-License-Identifier: GPL-2.0-or-later
//
// An Xbox controller's View and stick clicks, from GameController to what the game reads: a controller
// snapshot takes the place of the connected controllers.
#import <GameController/GameController.h>
#import <objc/runtime.h>

#include "ps4_pad.h"
#include <math.h>
#include <stdio.h>
#include <unistd.h>

volatile uint64_t g_ps4_videoout_flip_count;
int ps4_host_setting_vibration(void) { return 0; }
volatile int g_ps4_screenshot_request;
volatile int g_ps4_gnm_dump_request;
volatile int g_ps4_gnm_gpu_capture_request;
void ps4_metal_screen_request_close(void) {}
void ps4_metal_screen_request_terminate(void) {}

static NSArray<GCController *> *g_connected;
static int g_fail;

#define CHECK(cond, what)                                                                                              \
    do {                                                                                                               \
        if (!(cond)) {                                                                                                 \
            printf("FAIL line %d: %s\n", __LINE__, what);                                                              \
            g_fail = 1;                                                                                                \
        }                                                                                                              \
    } while (0)

typedef struct { uint32_t buttons; float low, high, side; } Seen; // acceleration along the pad's y, and its x

static Seen watch(int32_t handle, int ms) {
    Seen s = {0, 100, -100, 0};
    for (int i = 0; i < ms / 5; i++) {
        OrbisPadData d;
        if (scePadReadState(handle, &d) != 0) CHECK(false, "the pad is read");
        s.buttons |= d.buttons;
        s.low = fminf(s.low, d.acell.y);
        s.high = fmaxf(s.high, d.acell.y);
        s.side = d.acell.x;
        usleep(5000);
    }
    return s;
}

int main(void) {
    @autoreleasepool {
        method_setImplementation(class_getClassMethod(GCController.class, @selector(controllers)),
                                 imp_implementationWithBlock(^(id _) { return g_connected; }));
        GCController *pad = [GCController controllerWithExtendedGamepad];
        method_setImplementation(class_getInstanceMethod(object_getClass(pad), @selector(productCategory)),
                                 imp_implementationWithBlock(^(id _) { return GCProductCategoryXboxOne; }));
        g_connected = @[ pad ];
        GCExtendedGamepad *gp = pad.extendedGamepad;
        GCControllerButtonInput *view = gp.buttonOptions, *ls = gp.leftThumbstickButton, *rs = gp.rightThumbstickButton;
        if (!view || !ls || !rs) {
            printf("SKIP: the snapshot has no View or stick buttons\n");
            return 0;
        }
        const int32_t handle = scePadOpen(1, 0, 0, NULL);
        Seen s = watch(handle, 50);
        CHECK(s.buttons == 0 && s.high - s.low < 0.01f, "at rest");

        [view setValue:1];
        CHECK(watch(handle, 100).buttons == 0, "View waits");
        [view setValue:0];
        CHECK(watch(handle, 50).buttons == ORBIS_PAD_BUTTON_TOUCH_PAD, "a tap of View is the touch pad");
        watch(handle, 120);
        CHECK(watch(handle, 20).buttons == 0, "the tap ends");

        [view setValue:1];
        watch(handle, 50);
        [rs setValue:1];
        s = watch(handle, 400);
        CHECK(s.buttons == 0, "the game sees no button of View + right stick");
        CHECK(s.low < 0.3f && s.high > 1.7f, "View + right stick shakes");
        [rs setValue:0];
        watch(handle, 20);
        s = watch(handle, 50);
        CHECK(s.buttons == 0 && s.high - s.low < 0.01f, "the shake ends");

        [ls setValue:1];
        s = watch(handle, 400);
        CHECK(s.buttons == 0 && fabsf(s.side) > 0.95f, "View + left stick tilts");
        [view setValue:0];
        s = watch(handle, 400);
        CHECK(s.buttons == 0 && fabsf(s.side) < 0.05f, "the tilt ends with View, and the stick's click stays hidden");
        [ls setValue:0];
        watch(handle, 20);
        [ls setValue:1];
        CHECK(watch(handle, 20).buttons == ORBIS_PAD_BUTTON_L3, "a stick click alone reaches the game");
        [ls setValue:0];

        // The key and the controller together: it goes on until both let go.
        ps4_pad_handle_key(45, 1); // N
        [view setValue:1];
        [rs setValue:1];
        watch(handle, 100);
        g_connected = @[];
        watch(handle, 20);
        s = watch(handle, 300);
        CHECK(s.low < 0.3f && s.high > 1.7f, "the key goes on shaking without the controller");
        ps4_pad_handle_key(45, 0);
        watch(handle, 100);
        s = watch(handle, 50);
        CHECK(s.high - s.low < 0.01f, "all still");
    }
    if (!g_fail) printf("PASS\n");
    return g_fail;
}
