package cli

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const keptCopies = 20

var renameFile = os.Rename

type configFile struct {
	name string
	path string
	data []byte
	perm fs.FileMode
}

func openConfigFile(dir, name string) (*configFile, error) {
	path, err := filepath.EvalSymlinks(filepath.Join(dir, name))
	if err != nil {
		return nil, err
	}
	info, err := os.Stat(path)
	if err != nil {
		return nil, err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return &configFile{name: name, path: path, data: data, perm: info.Mode().Perm()}, nil
}

func (f *configFile) replace(edited []byte, history string) (written bool, err error) {
	for _, interrupted := range filesIn(filepath.Dir(f.path), "."+filepath.Base(f.path)+".", ".tmp") {
		os.Remove(interrupted)
	}
	if history != "" {
		if err := f.keepCopy(history); err != nil {
			return false, err
		}
	}
	draft, err := writeDraft(f.path, edited, f.perm)
	if err != nil {
		return false, err
	}
	defer os.Remove(draft)
	now, err := os.ReadFile(f.path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return false, err
	}
	if !bytes.Equal(now, f.data) {
		return false, nil
	}
	if err := renameFile(draft, f.path); err != nil {
		return false, err
	}
	return true, nil
}

func (f *configFile) keepCopy(history string) error {
	if err := os.MkdirAll(history, 0o755); err != nil {
		return err
	}
	prefix := strings.TrimSuffix(f.name, ".yaml") + "-"
	for _, interrupted := range filesIn(history, "."+prefix, ".tmp") {
		os.Remove(interrupted)
	}
	path := filepath.Join(history, prefix+time.Now().UTC().Format("20060102T150405.000000Z")+".yaml")
	draft, err := writeDraft(path, f.data, f.perm)
	if err != nil {
		return err
	}
	defer os.Remove(draft)
	if err := renameFile(draft, path); err != nil {
		return err
	}
	copies := filesIn(history, prefix, ".yaml")
	for _, oldest := range copies[:max(0, len(copies)-keptCopies)] {
		os.Remove(oldest)
	}
	return nil
}

func writeDraft(path string, data []byte, perm fs.FileMode) (string, error) {
	f, err := os.CreateTemp(filepath.Dir(path), "."+filepath.Base(path)+".*.tmp")
	if err != nil {
		return "", err
	}
	_, err = f.Write(data)
	if err := errors.Join(err, f.Chmod(perm), f.Sync(), f.Close()); err != nil {
		os.Remove(f.Name())
		return "", err
	}
	return f.Name(), nil
}

func filesIn(dir, prefix, suffix string) []string {
	entries, _ := os.ReadDir(dir)
	var paths []string
	for _, e := range entries {
		if strings.HasPrefix(e.Name(), prefix) && strings.HasSuffix(e.Name(), suffix) {
			paths = append(paths, filepath.Join(dir, e.Name()))
		}
	}
	return paths
}
