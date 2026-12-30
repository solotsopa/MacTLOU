// SPDX-License-Identifier: GPL-2.0-or-later

package hosttest

import (
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// TestBuildScriptGenerator runs the real scripts/build.sh with the system's /bin/bash (3.2 on macOS)
// up to its first cmake call, with and without ninja on PATH, and checks the arguments cmake gets.
// Without ninja the script must fall back to cmake's default generator. The tree is a temporary one
// whose cmake records its arguments and ends the script with status 42, so nothing is compiled.
func TestBuildScriptGenerator(t *testing.T) {
	script, err := os.ReadFile("../../scripts/build.sh")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name  string
		ninja bool
	}{{"without ninja", false}, {"with ninja", true}} {
		t.Run(tc.name, func(t *testing.T) {
			root := t.TempDir()
			tools := filepath.Join(root, "tools")
			record := filepath.Join(root, "cmake-args")
			write := func(path, text string, mode os.FileMode) {
				t.Helper()
				if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
					t.Fatal(err)
				}
				if err := os.WriteFile(path, []byte(text), mode); err != nil {
					t.Fatal(err)
				}
			}
			write(filepath.Join(root, "scripts", "build.sh"), string(script), 0o755)
			// The libraries built before gcn-recompiler are "already there".
			write(filepath.Join(root, "3rdparty/spirv-cross/libspirv-cross.a"), "", 0o644)
			write(filepath.Join(root, "3rdparty/libatrac9/libatrac9.a"), "", 0o644)
			write(filepath.Join(root, "3rdparty/gcn-recompiler/CMakeLists.txt"), "", 0o644)
			write(filepath.Join(tools, "cmake"), "#!/bin/sh\nprintf '%s\\n' \"$@\" >\"$CMAKE_RECORD\"\nexit 42\n", 0o755)
			if tc.ninja {
				write(filepath.Join(tools, "ninja"), "#!/bin/sh\nexit 0\n", 0o755)
			}

			cmd := exec.Command("/bin/bash", filepath.Join(root, "scripts", "build.sh"))
			// Only the system's folders: a ninja installed by Homebrew must not be found.
			cmd.Env = []string{"PATH=" + tools + ":/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR=" + root, "HOME=" + root, "CMAKE_RECORD=" + record}
			out, _ := cmd.CombinedOutput()
			if code := cmd.ProcessState.ExitCode(); code != 42 {
				t.Fatalf("build.sh ended with status %d before or without calling cmake:\n%s", code, out)
			}
			data, err := os.ReadFile(record)
			if err != nil {
				t.Fatal(err)
			}
			args := strings.Split(strings.TrimSuffix(string(data), "\n"), "\n")
			if slices.Contains(args, "") {
				t.Errorf("cmake got an empty argument: %q", args)
			}
			i := slices.Index(args, "-G")
			if got := i >= 0 && i+1 < len(args) && args[i+1] == "Ninja"; got != tc.ninja {
				t.Errorf("-G Ninja passed = %v, want %v: %q", got, tc.ninja, args)
			}
			if !slices.Contains(args, "3rdparty/gcn-recompiler") {
				t.Errorf("source folder missing: %q", args)
			}
		})
	}
}
