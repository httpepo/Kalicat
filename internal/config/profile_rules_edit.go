package config

func EditProfileRules(data []byte, changes ...func(*ProfileRules) error) ([]byte, error) {
	for _, change := range changes {
		edited, err := editYAML(ProfileRulesFile, data, change)
		if err != nil {
			return nil, err
		}
		data = edited
	}
	if _, err := parseProfileRules(ProfileRulesFile, data); err != nil {
		return nil, err
	}
	return data, nil
}
