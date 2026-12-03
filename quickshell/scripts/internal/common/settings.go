package common

import (
	"encoding/json"
	"os"
	"path/filepath"
)

// LoadSettings reads the settings JSON into a map. A missing or malformed file
// yields an empty map (never an error), matching the shell's tolerant reads.
func LoadSettings(path string) map[string]string {
	m := map[string]string{}
	data, err := os.ReadFile(path)
	if err != nil {
		return m
	}
	_ = json.Unmarshal(data, &m)
	return m
}

// SaveSettings writes the map as pretty JSON, atomically (temp file + rename).
func SaveSettings(path string, m map[string]string) error {
	data, err := json.MarshalIndent(m, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return err
	}
	if err := os.Rename(tmp, path); err != nil {
		return err
	}
	return nil
}

// SaveSetting updates a single key in the settings file.
func SaveSetting(path, key, value string) error {
	m := LoadSettings(path)
	m[key] = value
	return SaveSettings(path, m)
}

// UnsetSetting removes a key from the settings file.
func UnsetSetting(path, key string) error {
	m := LoadSettings(path)
	if _, ok := m[key]; !ok {
		return nil
	}
	delete(m, key)
	return SaveSettings(path, m)
}
