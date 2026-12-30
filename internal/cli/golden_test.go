package cli

import (
	"bytes"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var update = flag.Bool("update", false, "rewrite the golden files in testdata/")

var packageDir = func() string {
	dir, err := os.Getwd()
	if err != nil {
		panic(err)
	}
	return dir
}()

func golden(t *testing.T, name string, got []byte) {
	t.Helper()
	path := filepath.Join(packageDir, "testdata", name)
	if *update {
		if err := os.WriteFile(path, got, 0o644); err != nil {
			t.Fatal(err)
		}
		return
	}
	rewrite := fmt.Sprintf("go test ./internal/cli -run '^%s$' -update", t.Name())
	want, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("%v (%s writes it)", err, rewrite)
	}
	if !bytes.Equal(got, want) {
		t.Errorf("testdata/%s differs (- file, + now); %s rewrites it\n%s", name, rewrite, changedLines(string(want), string(got)))
	}
}

func changedLines(before, after string) string {
	old, now := strings.Split(before, "\n"), strings.Split(after, "\n")
	common := make([][]int, len(old)+1)
	for i := range common {
		common[i] = make([]int, len(now)+1)
	}
	for i := len(old) - 1; i >= 0; i-- {
		for k := len(now) - 1; k >= 0; k-- {
			common[i][k] = max(common[i+1][k], common[i][k+1])
			if old[i] == now[k] {
				common[i][k] = common[i+1][k+1] + 1
			}
		}
	}
	var b strings.Builder
	for i, k := 0, 0; i < len(old) || k < len(now); {
		switch {
		case i < len(old) && k < len(now) && old[i] == now[k]:
			i, k = i+1, k+1
		case k == len(now) || i < len(old) && common[i+1][k] >= common[i][k+1]:
			fmt.Fprintf(&b, "%4d - %s\n", i+1, old[i])
			i++
		default:
			fmt.Fprintf(&b, "%4d + %s\n", k+1, now[k])
			k++
		}
	}
	return b.String()
}
