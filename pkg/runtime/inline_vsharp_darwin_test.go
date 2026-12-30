// SPDX-License-Identifier: GPL-2.0-or-later

package recompruntime

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

// TestGcnInlineVsharpStride: a shader can build the V# of a table in its own code and OR the stride
// into dword 1. Without that stride every index reads the first record (wrong colours while aiming
// in The Last of Us Remastered).
func TestGcnInlineVsharpStride(t *testing.T) {
	clang, err := exec.LookPath("clang")
	if err != nil {
		t.Skip("clang is required for the native regression")
	}
	source := metalTestSource(t, "inline_vsharp.c")
	root := filepath.Dir(filepath.Dir(filepath.Dir(source)))
	gcn := filepath.Join(root, "3rdparty", "gcn-recompiler")
	libs := []string{filepath.Join(gcn, "libgcn_recompiler.a"), filepath.Join(root, "3rdparty", "spirv-cross", "libspirv-cross.a")}
	for _, l := range libs {
		if _, err := os.Stat(l); err != nil {
			t.Skipf("run scripts/build.sh first: %v", err)
		}
	}
	bin := filepath.Join(t.TempDir(), "inline-vsharp")
	args := append([]string{"-O2", "-I" + filepath.Join(gcn, "include"), source}, libs...)
	cmd := exec.Command(clang, append(args, "-lc++", "-o", bin)...)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("build native regression: %v\n%s", err, out)
	}
	if out, err := exec.Command(bin).CombinedOutput(); err != nil {
		t.Fatalf("native regression: %v\n%s", err, out)
	}
}
