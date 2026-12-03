package cli

import (
	"errors"
	"fmt"

	"qsh/internal/common"
)

// qsh settings get <key>   — print the value for a key ("" if unset)
// qsh settings set <k> <v> — set a key's value (persisted for all apps)
func (a *App) settingsCmd(args []string) error {
	switch {
	case len(args) == 2 && args[0] == "get":
		fmt.Fprintln(a.Out, a.settings()[args[1]])
		return nil
	case len(args) == 3 && args[0] == "set":
		return common.SaveSetting(a.Paths.SettingsPath, args[1], args[2])
	case len(args) == 2 && args[0] == "unset":
		return common.UnsetSetting(a.Paths.SettingsPath, args[1])
	default:
		return errors.New("usage: qsh settings get <key> | set <key> <value> | unset <key>")
	}
}
