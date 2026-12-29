// Reads what the player chose in the game's Create Server screen (Game tab).
//
// The game saves the choices to czero/settings.scr just before it starts the map. On the first map a
// plugin's cvars don't exist yet when the game sends them, so each plugin reads its own choice from
// the file. Our entries in that file come from mod_pack/server_options.scr.

#if defined _cscz_menu_included
  #endinput
#endif
#define _cscz_menu_included

#define CSCZ_SETTINGS_FILE "settings.scr"

// Call from plugin_init, after registering the cvar. name = the cvar, also its name in the file;
// seen = a cvar of the plugin's own that remembers the time of the file it read last.
stock cscz_read_menu_choice(const name[], cvar, seen) {
    if (!file_exists(CSCZ_SETTINGS_FILE)) return
    new time[16], last[16]
    num_to_str(GetFileTime(CSCZ_SETTINGS_FILE, FileTime_LastChange), time, charsmax(time))
    get_pcvar_string(seen, last, charsmax(last))
    if (equal(time, last)) return               // same map start as before: keep console changes
    set_pcvar_string(seen, time)

    new file = fopen(CSCZ_SETTINGS_FILE, "rt")
    if (!file) return
    new line[128], entry[48], bool:found = false
    formatex(entry, charsmax(entry), "^"%s^"", name)
    while (!feof(file)) {
        fgets(file, line, charsmax(line))
        trim(line)
        if (equal(line, entry)) found = true
        else if (found && equal(line, "{ ^"", 3)) {      // the chosen value: { "2.000000" } or { "1" }
            set_pcvar_num(cvar, str_to_num(line[3]))
            break
        }
    }
    fclose(file)
}

// Is a bonus round of round_modes being played? In a new-round event this is only right for plugins
// that come after round_modes in plugins.ini.
stock bool:cscz_is_bonus_round() {
    if (callfunc_begin("bonus_round", "round_modes.amxx") != 1) return false
    return callfunc_end() != 0
}
