// SPDX-License-Identifier: GPL-2.0-or-later

package hosttest

import (
	"os"
	"os/exec"
	"strings"
	"testing"
)

// TestSettings runs testdata/settings/main.c: the languages of the settings window (macOS locale
// to PS4 language, the trophy packs' languages, the translations) and the settings
// file.
func TestSettings(t *testing.T) {
	bin := buildHostC(t, "settings",
		"../runtime/core/ps4_language.c",
		"../runtime/core/ps4_settings_file.c",
		"../runtime/modules/libSceSystemService/ps4_settings_text.c")
	for _, c := range []string{"pick", "name", "texts", "trp", "file"} {
		t.Run(c, func(t *testing.T) {
			out, err := exec.Command(bin, c, t.TempDir()).CombinedOutput()
			if err != nil || !strings.Contains(string(out), "PASS "+c) {
				t.Fatalf("%v\n%s", err, out)
			}
		})
	}
}

// The version in the settings window is the builder's.
func TestSettingsVersion(t *testing.T) {
	version, err := os.ReadFile("../../builder/VERSION")
	if err != nil {
		t.Fatal(err)
	}
	header, err := os.ReadFile("../runtime/core/mactlou_version.h")
	if err != nil {
		t.Fatal(err)
	}
	if want := "MACTLOU_VERSION \"" + strings.TrimSpace(string(version)) + "\""; !strings.Contains(string(header), want) {
		t.Fatalf("mactlou_version.h does not have %s", want)
	}
}
