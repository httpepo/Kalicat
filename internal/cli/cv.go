package cli

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
)

const (
	cvSchema = 1
	cvCopies = 20
)

var renameCV = os.Rename

type cvReport struct {
	Schema   int              `json:"schema"`
	Version  string           `json:"version"`
	CV       *config.MasterCV `json:"cv"`
	Problems []string         `json:"problems"`
}

type cvSaved struct {
	Schema   int      `json:"schema"`
	Saved    bool     `json:"saved"`
	Version  string   `json:"version,omitempty"`
	Reason   string   `json:"reason,omitempty"`
	Problems []string `json:"problems,omitzero"`
}

func newCVCmd(g *globals) *cobra.Command {
	show := &cobra.Command{
		Use:   "show",
		Short: "Print master_cv.yaml as JSON, with its version and its problems",
		Long: `Prints the resume as written in config/master_cv.yaml, the version of the file
(its SHA-256) and the problems that keep the engine from using it. A file with
problems is printed too, so that they can be fixed; only YAML that cannot be
read fails.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			data, err := os.ReadFile(filepath.Join(g.configDir, config.MasterCVFile))
			if err != nil {
				return err
			}
			cv, problems, err := config.ReadMasterCV(data)
			if err != nil {
				return err
			}
			return printJSON(cmd, cvReport{Schema: cvSchema, Version: cv.Version, CV: cv, Problems: problems})
		},
	}
	save := &cobra.Command{
		Use:   "save",
		Short: "Write an edited resume, read as JSON from stdin, to master_cv.yaml",
		Long: `Reads {"version": ..., "cv": ...} from stdin, what cv show printed with the
edits made to it, and writes to config/master_cv.yaml only what changed: the
comments, blank lines, key order and quotes of everything else stay.

Prints {"saved": true} with the new version. Writes nothing and prints
{"saved": false} when the file is not the version that was edited any more
("changed") or when the engine would refuse the result ("invalid", with the
problems). The previous file is kept in data/cv_history, the last 20.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			result, err := saveCV(g, cmd.InOrStdin())
			if err != nil {
				return err
			}
			return printJSON(cmd, result)
		},
	}
	cmd := &cobra.Command{Use: "cv", Short: "Read and edit master_cv.yaml as JSON"}
	cmd.AddCommand(show, save)
	return cmd
}

func saveCV(g *globals, in io.Reader) (*cvSaved, error) {
	var edit cvReport
	dec := json.NewDecoder(in)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&edit); err != nil {
		return nil, fmt.Errorf("the edited resume on stdin: %w", err)
	}
	if edit.CV == nil {
		return nil, errors.New(`the edited resume on stdin has no "cv"`)
	}
	path, err := filepath.EvalSymlinks(filepath.Join(g.configDir, config.MasterCVFile))
	if err != nil {
		return nil, err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}

	changed := &cvSaved{Schema: cvSchema, Reason: "changed", Problems: []string{}}
	if config.MasterCVVersion(data) != edit.Version {
		return changed, nil
	}
	edited, problems, err := config.EditMasterCV(data, edit.CV)
	if err != nil {
		return nil, err
	}
	if len(problems) > 0 {
		return &cvSaved{Schema: cvSchema, Reason: "invalid", Problems: problems}, nil
	}
	if !bytes.Equal(edited, data) {
		eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile))
		if err != nil {
			return nil, err
		}
		written, err := replaceCV(path, filepath.Join(eng.Paths.DataDir, "cv_history"), data, edited)
		if err != nil {
			return nil, err
		}
		if !written {
			return changed, nil
		}
	}
	return &cvSaved{Schema: cvSchema, Saved: true, Version: config.MasterCVVersion(edited)}, nil
}

func replaceCV(path, history string, old, edited []byte) (written bool, err error) {
	info, err := os.Stat(path)
	if err != nil {
		return false, err
	}
	if err := os.MkdirAll(history, 0o755); err != nil {
		return false, err
	}
	interrupted := cvFiles(filepath.Dir(path), "."+filepath.Base(path)+".", ".tmp")
	for _, draft := range append(interrupted, cvFiles(history, ".master_cv-", ".tmp")...) {
		os.Remove(draft)
	}
	oldCopy := filepath.Join(history, "master_cv-"+time.Now().UTC().Format("20060102T150405.000000Z")+".yaml")
	oldDraft, err := writeCVDraft(oldCopy, old, info.Mode().Perm())
	if err != nil {
		return false, err
	}
	defer os.Remove(oldDraft)
	if err := renameCV(oldDraft, oldCopy); err != nil {
		return false, err
	}
	editedDraft, err := writeCVDraft(path, edited, info.Mode().Perm())
	if err != nil {
		return false, err
	}
	defer os.Remove(editedDraft)
	if now, err := os.ReadFile(path); err != nil || !bytes.Equal(now, old) {
		return false, err
	}
	if err := renameCV(editedDraft, path); err != nil {
		return false, err
	}
	copies := cvFiles(history, "master_cv-", ".yaml")
	for _, oldest := range copies[:max(0, len(copies)-cvCopies)] {
		os.Remove(oldest)
	}
	return true, nil
}

func writeCVDraft(path string, data []byte, perm fs.FileMode) (string, error) {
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

func cvFiles(dir, prefix, suffix string) []string {
	entries, _ := os.ReadDir(dir)
	var paths []string
	for _, e := range entries {
		if strings.HasPrefix(e.Name(), prefix) && strings.HasSuffix(e.Name(), suffix) {
			paths = append(paths, filepath.Join(dir, e.Name()))
		}
	}
	return paths
}
