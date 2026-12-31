package cli

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
)

const cvSchema = 1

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
problems). The previous file is kept in data/cv_history: the first one and the
last 19.`,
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
	file, err := openConfigFile(g.configDir, config.MasterCVFile)
	if err != nil {
		return nil, err
	}
	defer file.close()

	changed := &cvSaved{Schema: cvSchema, Reason: "changed", Problems: []string{}}
	if config.MasterCVVersion(file.data) != edit.Version {
		return changed, nil
	}
	edited, problems, err := config.EditMasterCV(file.data, edit.CV)
	if err != nil {
		return nil, err
	}
	if len(problems) > 0 {
		return &cvSaved{Schema: cvSchema, Reason: "invalid", Problems: problems}, nil
	}
	if !bytes.Equal(edited, file.data) {
		eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile))
		if err != nil {
			return nil, err
		}
		err = file.replace(edited, filepath.Join(eng.Paths.DataDir, "cv_history"))
		if errors.Is(err, errFileChanged) {
			return changed, nil
		}
		if err != nil {
			return nil, err
		}
	}
	return &cvSaved{Schema: cvSchema, Saved: true, Version: config.MasterCVVersion(edited)}, nil
}
