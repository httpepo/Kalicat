package cli

import (
	"bytes"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/httpepo/kalico/internal/config"
)

const keptCopies = 20

var (
	renameFile     = os.Rename
	errFileChanged = errors.New("changed while it was being saved: try again")
)

type configFile struct {
	name   string
	path   string
	data   []byte
	perm   fs.FileMode
	locked *os.File
}

func openConfigFile(dir, name string) (*configFile, error) {
	folder, err := os.Open(dir)
	if err != nil {
		return nil, err
	}
	f := &configFile{name: name, path: filepath.Join(dir, name), perm: 0o600, locked: folder}
	err = syscall.Flock(int(folder.Fd()), syscall.LOCK_EX)
	if err == nil {
		err = f.read()
	}
	if err != nil && !(name == config.EngineFile && errors.Is(err, fs.ErrNotExist)) {
		f.close()
		return nil, err
	}
	return f, nil
}

func (f *configFile) read() error {
	path, err := filepath.EvalSymlinks(f.path)
	if err != nil {
		return err
	}
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	f.path, f.perm = path, info.Mode().Perm()
	f.data, err = os.ReadFile(path)
	return err
}

func (f *configFile) close() { f.locked.Close() }

func editEngine(dir string, change func(*config.Engine) error) error {
	file, err := openConfigFile(dir, config.EngineFile)
	if err != nil {
		return err
	}
	defer file.close()
	edited, err := config.EditEngine(file.data, change)
	if err != nil || bytes.Equal(edited, file.data) {
		return err
	}
	history, err := configHistory(dir)
	if err != nil {
		return err
	}
	return file.replace(edited, history)
}

func configHistory(dir string) (string, error) {
	eng, err := config.LoadEngine(filepath.Join(dir, config.EngineFile))
	if err != nil {
		return "", err
	}
	return filepath.Join(eng.Paths.DataDir, "config_history"), nil
}

func (f *configFile) replace(edited []byte, history string) error {
	for _, interrupted := range filesIn(filepath.Dir(f.path), "."+filepath.Base(f.path)+".", ".tmp") {
		os.Remove(interrupted)
	}
	if len(f.data) > 0 {
		if err := f.keepCopy(history); err != nil {
			return err
		}
	}
	draft, err := writeDraft(f.path, edited, f.perm)
	if err != nil {
		return err
	}
	defer os.Remove(draft)
	now, err := os.ReadFile(f.path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	if !bytes.Equal(now, f.data) {
		return fmt.Errorf("%s %w", f.name, errFileChanged)
	}
	return renameFile(draft, f.path)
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
	if extra := len(copies) - keptCopies; extra > 0 {
		for _, old := range copies[1 : 1+extra] {
			os.Remove(old)
		}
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
