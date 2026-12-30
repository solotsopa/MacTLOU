// SPDX-License-Identifier: GPL-2.0-or-later

package emitter

import (
	"testing"

	"ps4-recomp/pkg/elfloader"
)

// The hooks apply only to an executable with the expected code at every address.
func TestGameHooksMatchCode(t *testing.T) {
	for _, loaded := range []*elfloader.LoadedELF{nil, {MemoryImage: make([]byte, 0x1000)}} {
		if hooks, scales := gameHooksFor(loaded); hooks != nil || scales != nil {
			t.Fatal("hooks without the game's code")
		}
	}
	image := make([]byte, 0xb00000)
	for _, h := range gameHookSets[0].hooks {
		copy(image[h.addr:], h.code)
	}
	for _, s := range gameHookSets[0].scales {
		copy(image[s.from:], s.code)
	}
	loaded := &elfloader.LoadedELF{MemoryImage: image}
	hooks, scales := gameHooksFor(loaded)
	if len(hooks) != 2 || hooks[0x297440] != "ps4_tlou_camera_input" || hooks[0x56b6e0] != "ps4_tlou_aim_input" {
		t.Fatalf("hooks = %v", hooks)
	}
	if len(scales) != 2 || scales[0xa4d496].xmm != 4 || scales[0xa4d4df].variable != "ps4_mouse_stick_boost" {
		t.Fatalf("scales = %v", scales)
	}
	for _, addr := range []uint64{0x754610, 0xa4d4d6} {
		image[addr]++
		if hooks, scales := gameHooksFor(loaded); hooks != nil || scales != nil {
			t.Fatalf("hooks used although the code at %#x differs", addr)
		}
		image[addr]--
	}
}
