// SPDX-License-Identifier: GPL-2.0-or-later

package hosttest

import (
	"os/exec"
	"path/filepath"
	"testing"
)

func TestPadControl(t *testing.T) {
	if _, err := exec.LookPath("clang"); err != nil {
		t.Skip("clang not found")
	}
	bin := filepath.Join(t.TempDir(), "pad-control")
	const pad = "../runtime/modules/libScePad"
	cmd := exec.Command("clang", "-O2", "-std=gnu11", "-fobjc-arc",
		"-I../runtime/core", "-I"+pad, "-framework", "Cocoa", "-framework", "GameController", "-framework", "CoreHaptics",
		"testdata/pad_control/main.c", pad+"/ps4_pad.m", pad+"/ps4_pad_motion.c", pad+"/ps4_pad_touch.c", pad+"/ps4_pad_map.c", pad+"/ps4_mouse_look.c", "-o", bin)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("building pad control regression: %v\n%s", err, out)
	}
	if out, err := exec.Command(bin, filepath.Join(t.TempDir(), "pad.ctl")).CombinedOutput(); err != nil {
		t.Fatalf("pad control regression: %v\n%s", err, out)
	}
}

// TestPadXbox reads a simulated Xbox controller through the whole pad module: View as the touch pad, and
// its combinations with the sticks that shake and tilt the pad.
func TestPadXbox(t *testing.T) {
	if _, err := exec.LookPath("clang"); err != nil {
		t.Skip("clang not found")
	}
	bin := filepath.Join(t.TempDir(), "pad-xbox")
	const pad = "../runtime/modules/libScePad"
	cmd := exec.Command("clang", "-O2", "-std=gnu11", "-fobjc-arc",
		"-I../runtime/core", "-I"+pad, "-framework", "Cocoa", "-framework", "GameController", "-framework", "CoreHaptics",
		"testdata/pad_xbox/main.m", pad+"/ps4_pad.m", pad+"/ps4_pad_motion.c", pad+"/ps4_pad_touch.c", pad+"/ps4_pad_map.c", pad+"/ps4_mouse_look.c", "-o", bin)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("building the Xbox controller test: %v\n%s", err, out)
	}
	out, err := exec.Command(bin).CombinedOutput()
	if err != nil {
		t.Fatalf("Xbox controller: %v\n%s", err, out)
	}
	t.Logf("%s", out)
}
