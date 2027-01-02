package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestReason(t *testing.T) {
	for text, want := range map[string]string{
		"load runtime FairPlay profile: open pinned restore image: open remote image: server returned 403 Forbidden without byte-range support": "refuses Apple's download server",
		`Get "https://p22-buy.itunes.apple.com/x?guid=SECRET": dial tcp: lookup p22-buy.itunes.apple.com: no such host`:                         "check the connection",
		"the authenticated Apple Account does not own this IPA; retry with the account used to download the app":                                "another Apple ID",
		`something new at https://a.example/b?token=SECRET happened`:                                                                            "something new at https://a.example/b happened",
	} {
		if got := reason(text); !strings.Contains(got, want) || strings.Contains(got, "SECRET") {
			t.Errorf("%q: %q", text, got)
		}
	}
	said := tail{}
	said.Write([]byte("decrypting app\nerror: one\nerror: two: three\n"))
	if said.lastError() != "two: three" {
		t.Errorf("%q", said.lastError())
	}
}

func TestBundledHermes(t *testing.T) {
	dir := t.TempDir()
	bin := filepath.Join(dir, "hermes")
	if err := os.WriteFile(bin, []byte("prebuilt"), 0o755); err != nil {
		t.Fatal(err)
	}
	for _, test := range []struct {
		name, path, wantErr string
	}{
		{"missing environment variable", "", "HERMES_BIN is not set"},
		{"missing file", filepath.Join(dir, "absent"), "missing at"},
		{"directory", dir, "not a regular file"},
		{"regular file", bin, ""},
	} {
		t.Run(test.name, func(t *testing.T) {
			t.Setenv("HERMES_BIN", test.path)
			got, err := bundledHermes()
			if test.wantErr != "" {
				if err == nil || !strings.Contains(err.Error(), test.wantErr) || got != "" {
					t.Fatalf("bundledHermes() = %q, %v; want error containing %q", got, err, test.wantErr)
				}
				return
			}
			if err != nil || got != bin {
				t.Fatalf("bundledHermes() = %q, %v; want %q", got, err, bin)
			}
		})
	}
}
