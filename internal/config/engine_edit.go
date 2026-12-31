package config

import (
	"errors"
	"fmt"
	"net/url"
	"os"
	"reflect"
	"strconv"
	"strings"
)

type EngineSetting struct {
	Key   string
	Value func(*Engine) any
	set   func(*Engine, string) error
}

var EngineSettings = []EngineSetting{
	countSetting("application.max_per_day", func(e *Engine) *int { return &e.Application.MaxPerDay }),
	countSetting("application.min_interval_minutes", func(e *Engine) *int { return &e.Application.MinIntervalMinutes }),
	countSetting("application.max_interval_minutes", func(e *Engine) *int { return &e.Application.MaxIntervalMinutes }),
	countSetting("application.company_cooldown_days", func(e *Engine) *int { return &e.Application.CooldownDays }),
	switchSetting("application.keep_awake", func(e *Engine) **bool { return &e.Application.KeepAwake }),
	switchSetting("alerts.mac_notification", func(e *Engine) **bool { return &e.Alerts.MacNotification }),
	switchSetting("alerts.email", func(e *Engine) **bool { return &e.Alerts.Email }),
	textSetting("llm.base_url", func(e *Engine) *string { return &e.LLM.BaseURL }, webAddress),
	textSetting("llm.chat_model", func(e *Engine) *string { return &e.LLM.ChatModel }, filledIn),
	countSetting("llm.timeout_seconds", func(e *Engine) *int { return &e.LLM.TimeoutSeconds }),
	textSetting("llm.reranker_url", func(e *Engine) *string { return &e.LLM.RerankerURL }, emptyOr(webAddress)),
	textSetting("browser.chrome_path", func(e *Engine) *string { return &e.Browser.ChromePath }, emptyOr(program)),
}

func countSetting(key string, field func(*Engine) *int) EngineSetting {
	return EngineSetting{key, func(e *Engine) any { return *field(e) }, func(e *Engine, value string) error {
		n, err := strconv.Atoi(value)
		if err != nil || n < 1 {
			return fmt.Errorf("must be a whole number, 1 or more, not %q", value)
		}
		*field(e) = n
		return nil
	}}
}

func switchSetting(key string, field func(*Engine) **bool) EngineSetting {
	return EngineSetting{key, func(e *Engine) any { return *field(e) == nil || **field(e) }, func(e *Engine, value string) error {
		if value != "true" && value != "false" {
			return fmt.Errorf("must be true or false, not %q", value)
		}
		*field(e) = new(value == "true")
		return nil
	}}
}

func textSetting(key string, field func(*Engine) *string, check func(string) error) EngineSetting {
	return EngineSetting{key, func(e *Engine) any { return *field(e) }, func(e *Engine, value string) error {
		if err := check(value); err != nil {
			return err
		}
		*field(e) = value
		return nil
	}}
}

func filledIn(value string) error {
	if strings.TrimSpace(value) == "" {
		return errors.New("must not be empty")
	}
	return nil
}

func webAddress(value string) error {
	if u, err := url.Parse(value); err != nil || u.Scheme != "http" && u.Scheme != "https" || u.Host == "" {
		return fmt.Errorf("must be an http or https address, not %q", value)
	}
	return nil
}

func program(value string) error {
	if !IsProgram(value) {
		return fmt.Errorf("must be a program on this computer, not %q", value)
	}
	return nil
}

func IsProgram(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.Mode().IsRegular() && info.Mode().Perm()&0o111 != 0
}

func emptyOr(check func(string) error) func(string) error {
	return func(value string) error {
		if value == "" {
			return nil
		}
		return check(value)
	}
}

func (e *Engine) Set(pair string) error {
	key, value, found := strings.Cut(pair, "=")
	if !found {
		return fmt.Errorf("%q is not in the form key=value", pair)
	}
	for _, s := range EngineSettings {
		if s.Key == key {
			if err := s.set(e, value); err != nil {
				return fmt.Errorf("%s %w", key, err)
			}
			return nil
		}
	}
	return fmt.Errorf("%q is not a setting that can be changed here", key)
}

func EditEngine(data []byte, change func(*Engine) error) ([]byte, error) {
	var was, want, got Engine
	if err := errors.Join(decodeStrictData(EngineFile, data, &was), decodeStrictData(EngineFile, data, &want)); err != nil {
		return nil, err
	}
	if err := change(&want); err != nil {
		return nil, err
	}
	if same(reflect.ValueOf(was), reflect.ValueOf(want)) {
		return data, nil
	}
	edited, err := rewriteYAML(EngineFile, data, reflect.ValueOf(was), reflect.ValueOf(want))
	if err != nil {
		return nil, err
	}
	if err := decodeStrictData(EngineFile, edited, &got); err != nil || !same(reflect.ValueOf(got), reflect.ValueOf(want)) {
		return nil, fmt.Errorf("the edited %s does not read back as asked: change it in the file", EngineFile)
	}
	if _, err := parseEngine(EngineFile, edited); err != nil {
		return nil, err
	}
	return edited, nil
}
