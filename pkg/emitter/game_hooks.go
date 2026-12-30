// SPDX-License-Identifier: GPL-2.0-or-later

package emitter

import (
	"bytes"
	"strconv"

	"ps4-recomp/pkg/elfloader"
)

// gameHook calls a runtime function at the start of a guest function: hook(GuestContext *ctx) sees the
// guest registers as the function gets them, may change them and guest memory, and the function then runs.
type gameHook struct {
	addr uint64
	code []byte // the function's first bytes
	hook string
}

// gameScale multiplies the scalar float in an xmm register by a runtime variable, before one instruction.
type gameScale struct {
	at       uint64 // the instruction
	from     uint64
	code     []byte // the code from address from on, the instruction included
	xmm      int
	variable string // volatile float
}

type gameHookSet struct {
	hooks  []gameHook
	scales []gameScale
}

// gameHookSets lists the hooks of each known executable. A set is used only when all of its places have
// the expected code.
var gameHookSets = []gameHookSet{
	// The Last of Us Remastered 1.11: mouse look (ps4_mouse_look_hook.c).
	{hooks: []gameHook{
		{0x297440, []byte{0x55, 0x48, 0x89, 0xe5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x53, 0x48, 0x81, 0xec,
			0x08, 0x01, 0x00, 0x00, 0x49, 0x89, 0xfd, 0x49}, "ps4_tlou_camera_input"},
		{0x56b6e0, []byte{0x55, 0x48, 0x89, 0xe5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x53, 0x48, 0x81, 0xec,
			0x48, 0x03, 0x00, 0x00, 0x49, 0x89, 0xf4, 0x48}, "ps4_tlou_aim_input"},
		// called by the hooks
		{0x49c630, []byte{0x55, 0x48, 0x89, 0xe5, 0x53, 0x50, 0x31, 0xc0, 0x83, 0xff, 0x01, 0x77}, ""},
		{0x754610, []byte{0x55, 0x48, 0x89, 0xe5, 0x41, 0x57, 0x41, 0x56, 0x53, 0x48, 0x83, 0xec, 0x28}, ""},
	}, scales: []gameScale{
		// The pad conversion's right stick x and y: vminps, vmaxps (the clamp to -1..1), then the store.
		{0xa4d496, 0xa4d48d, []byte{0xc4, 0xc1, 0x58, 0x5d, 0xe0, 0xc5, 0xd8, 0x5f, 0xe0, 0xc5, 0xfa, 0x11, 0x67, 0x18}, 4, "ps4_mouse_stick_boost"},
		{0xa4d4df, 0xa4d4d6, []byte{0xc4, 0xc1, 0x58, 0x5d, 0xe0, 0xc5, 0xd8, 0x5f, 0xe0, 0xc5, 0xfa, 0x11, 0x67, 0x1c}, 4, "ps4_mouse_stick_boost"},
	}},
}

// gameHooksFor returns the hook of each hooked function of the loaded executable, and the scales by their
// instruction.
func gameHooksFor(loaded *elfloader.LoadedELF) (map[uint64]string, map[uint64]gameScale) {
	if loaded == nil {
		return nil, nil
	}
	matches := func(addr uint64, code []byte) bool {
		end := addr + uint64(len(code))
		return end <= uint64(len(loaded.MemoryImage)) && bytes.Equal(loaded.MemoryImage[addr:end], code)
	}
sets:
	for _, set := range gameHookSets {
		hooks, scales := map[uint64]string{}, map[uint64]gameScale{}
		for _, s := range set.scales {
			if !matches(s.from, s.code) {
				continue sets
			}
			scales[s.at] = s
		}
		for _, h := range set.hooks {
			if !matches(h.addr, h.code) {
				continue sets
			}
			if h.hook != "" {
				hooks[h.addr] = h.hook
			}
		}
		return hooks, scales
	}
	return nil, nil
}

// writeGameScale emits a scale; x16 and v30 are free between instructions.
func writeGameScale(w *bytes.Buffer, s gameScale) {
	reg := strconv.Itoa(s.xmm)
	w.WriteString("    adrp x16, _" + s.variable + "@PAGE\n    ldr  s30, [x16, _" + s.variable + "@PAGEOFF]\n")
	w.WriteString("    fmul s30, s" + reg + ", s30\n    mov  v" + reg + ".s[0], v30.s[0]\n")
}

// writeGameHook emits the call of a hook, after the function's prologue: _recomp_call_shim stores the
// guest registers to ctx, calls the hook and loads them again.
func writeGameHook(w *bytes.Buffer, hook string, addr uint64) {
	w.WriteString("    adrp x0, _" + hook + "@PAGE\n    add  x0, x0, _" + hook + "@PAGEOFF\n")
	w.WriteString("    movz x1, #0x" + strconv.FormatUint(addr&0xffff, 16) + "\n")
	w.WriteString("    movk x1, #0x" + strconv.FormatUint(addr>>16&0xffff, 16) + ", lsl #16\n")
	w.WriteString("    bl   _recomp_call_shim\n")
}
