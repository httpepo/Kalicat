package cli

import (
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
)

func newImportCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "import <folder>",
		Short: "Copy config/ and data/ of another Kalicat folder into this one",
		Long: `Copies config/ and data/ of another Kalicat folder into the current one. The
other folder is only read, even while its agents use the database.

Refuses when config/master_cv.yaml or data/jobs.db already exist here. Browser
locks, sockets and links to folders stay behind. Nothing goes into place until
everything is copied, so an interrupted import can run again.`,
		Args: cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			return importFolder(cmd, args[0])
		},
	}
}

const (
	importUnfinished = ".kalico-import-unfinished"
	importReady      = ".kalico-import-ready"
)

func importFolder(cmd *cobra.Command, from string) error {
	if !importStoppedBeforeConfig() {
		if err := refuseImport(from); err != nil {
			return err
		}
		if err := errors.Join(os.RemoveAll(importUnfinished), os.RemoveAll(importReady)); err != nil {
			return err
		}
		err := copyForImport(cmd.Context(), from)
		if err == nil {
			err = refuseImport(from)
		}
		if err != nil {
			return errors.Join(err, os.RemoveAll(importUnfinished))
		}
		if err := os.Rename(importUnfinished, importReady); err != nil {
			return err
		}
		if err := putInPlace(cmd, "data"); err != nil {
			return err
		}
	}
	if err := putInPlace(cmd, "config"); err != nil {
		return err
	}
	return os.RemoveAll(importReady)
}

func importStoppedBeforeConfig() bool {
	return fileExists(filepath.Join(importReady, "config")) && !fileExists(filepath.Join(importReady, "data")) &&
		!fileExists(filepath.Join("config", config.MasterCVFile))
}

func refuseImport(from string) error {
	source, err := os.Stat(from)
	if err != nil {
		return err
	}
	here, err := os.Stat(".")
	if err != nil {
		return err
	}
	if os.SameFile(source, here) {
		return fmt.Errorf("%s is the current folder: give another Kalicat folder", from)
	}
	if info, err := os.Stat(filepath.Join(from, "config")); err != nil || !info.IsDir() {
		return fmt.Errorf("%s has no config folder: it is not a Kalicat folder", from)
	}
	for _, used := range []string{filepath.Join("config", config.MasterCVFile), filepath.Join("data", "jobs.db")} {
		if _, err := os.Lstat(used); !errors.Is(err, fs.ErrNotExist) {
			return fmt.Errorf("%s already exists here: import never replaces it", used)
		}
	}
	return nil
}

func copyForImport(ctx context.Context, from string) error {
	source, target := filepath.Join(from, "data"), filepath.Join(importUnfinished, "data")
	if err := os.MkdirAll(target, 0o700); err != nil {
		return err
	}
	if !missing(source) {
		if err := copyTree(ctx, source, target); err != nil {
			return err
		}
		if err := copyDatabase(ctx, filepath.Join(source, "jobs.db"), filepath.Join(target, "jobs.db")); err != nil {
			return err
		}
	}
	return copyTree(ctx, filepath.Join(from, "config"), filepath.Join(importUnfinished, "config"))
}

func copyDatabase(ctx context.Context, from, to string) error {
	if missing(from) {
		return nil
	}
	info, err := os.Stat(from)
	if err != nil {
		return err
	}
	if err := db.Copy(ctx, from, to); err != nil {
		return err
	}
	return os.Chmod(to, info.Mode().Perm())
}

func copyTree(ctx context.Context, from, to string) error {
	info, err := os.Stat(from)
	if err != nil {
		return err
	}
	entries, err := os.ReadDir(from)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(to, info.Mode().Perm()|0o700); err != nil {
		return err
	}
	for _, e := range entries {
		if err := ctx.Err(); err != nil {
			return err
		}
		if staysBehind(e.Name()) {
			continue
		}
		source, target := filepath.Join(from, e.Name()), filepath.Join(to, e.Name())
		if e.IsDir() {
			err = copyTree(ctx, source, target)
		} else {
			err = copyRegularFile(source, target)
		}
		if err != nil && !missing(source) {
			return err
		}
	}
	return nil
}

func staysBehind(name string) bool {
	return strings.HasPrefix(name, "jobs.db") || strings.HasPrefix(name, "Singleton")
}

func copyRegularFile(from, to string) error {
	info, err := os.Stat(from)
	if err != nil || !info.Mode().IsRegular() {
		return err
	}
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(to, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	return errors.Join(err, out.Chmod(info.Mode().Perm()), out.Close())
}

func missing(path string) bool {
	_, err := os.Stat(path)
	return errors.Is(err, fs.ErrNotExist)
}

func putInPlace(cmd *cobra.Command, name string) error {
	copied := filepath.Join(importReady, name)
	files := 0
	if err := filepath.WalkDir(copied, func(_ string, e fs.DirEntry, err error) error {
		if err == nil && !e.IsDir() {
			files++
		}
		return err
	}); err != nil {
		return err
	}
	if err := moveInto(copied, name); err != nil {
		return err
	}
	printf(cmd, "%s: %d file(s) copied\n", name, files)
	return nil
}

func moveInto(from, to string) error {
	err := os.Rename(from, to)
	if !errors.Is(err, fs.ErrExist) {
		return err
	}
	entries, err := os.ReadDir(from)
	if err != nil {
		return err
	}
	for _, e := range entries {
		if err := moveInto(filepath.Join(from, e.Name()), filepath.Join(to, e.Name())); err != nil {
			return err
		}
	}
	return os.Remove(from)
}
