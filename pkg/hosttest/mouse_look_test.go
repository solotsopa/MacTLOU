// SPDX-License-Identifier: GPL-2.0-or-later

package hosttest

import "testing"

// TestMouseLook drives ps4_mouse_look.c with fixed times.
func TestMouseLook(t *testing.T) {
	bin := buildHostCFlags(t, "mouse_look", []string{"-lm"}, "../runtime/modules/libScePad/ps4_mouse_look.c")
	runHostCases(t, bin, []string{"frames", "handover", "stick", "buttons", "push", "turns"})
}
