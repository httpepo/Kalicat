package config

func EditProfileRules(data []byte, change func(*ProfileRules) error) ([]byte, error) {
	edited, err := editYAML(ProfileRulesFile, data, change)
	if err != nil {
		return nil, err
	}
	if _, err := parseProfileRules(ProfileRulesFile, edited); err != nil {
		return nil, err
	}
	return edited, nil
}
