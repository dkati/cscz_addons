#include <amxmodx>
#include <cscz_menu>

// Stats box: one green box at the top left (HUD channel 1), for every human player.
// Replaces the old showenemies + headshot_pun plugins.
//
//   Πόσες νίκις έχομι: 3                     <- own team's round wins
//   Ζωντανοί Γιούφτοι: 2                     <- enemies alive (only for players on a team)
//
//   == 12 τιμπες συνολικά, 30 κιλς (40%) ==  <- CT headshots / kills
//   Player1: 8 τίμπες,15 κιλς (53%)
//
//   == Όπλα ==                               <- your own kills per weapon, one per line,
//   ak47 5                                      most kills first (all of them)
//   awp 2
//
// J ("weapons_table"): a menu with every player (both teams, bots too, most kills first); picking
// one shows that player's kills per weapon in the same menu spot, one weapon per line.
//
// Kills are NOT counted by this plugin: they are read from the game with get_user_frags(),
// so they always match the scoreboard (team kills -1, suicides -1, bomb defuse/plant +3,
// frags kept when a player switches team). The plugin only counts what the scoreboard does not
// track: headshots and kills per weapon (team kills don't count).
//
// O ("data_toggle"): each player can hide the kill / headshot / weapon part and the key list
// (hotkeys_hud); the box then shows "Press O to show data" under the team lines.
//
// Console setting (can be changed live):
//   amx_hudcol_y  0.20   top of the box (0.0 = top .. 1.0 = bottom); the key list (hotkeys_hud)
//                        follows right below it
//
// HUD channels: 1 = this, 2 + 4 = hotkeys_hud (green / red lines), 3 = wallhack.

#define HUD_COL_X     0.005
#define HUD_CHANNEL   1
#define TASK_REFRESH  1337

// Per-player counters (index 1 to 32)
new g_PlayerHeadshots[33]

// Kills per weapon. Names as the game reports them in its death messages; anything else -> "other".
new const g_WeaponName[][] = {
    "ak47", "m4a1", "awp", "deagle", "usp", "glock18", "p228", "elite", "fiveseven", "mp5navy",
    "ump45", "p90", "mac10", "tmp", "famas", "galil", "aug", "sg552", "scout", "sg550", "g3sg1",
    "m249", "m3", "xm1014", "knife", "grenade", "other"
}
// shorter names for the box
new const g_WeaponShow[][] = {
    "ak47", "m4a1", "awp", "deagle", "usp", "glock", "p228", "elites", "five-seven", "mp5",
    "ump", "p90", "mac10", "tmp", "famas", "galil", "aug", "sg552", "scout", "sg550", "g3sg1",
    "m249", "m3", "xm1014", "knife", "HE", "other"
}
#define NUM_WEAPONS sizeof(g_WeaponName)
new g_WeaponKills[33][NUM_WEAPONS]

// Team scores, caught from the game's TeamScore message
new g_ScoreCT = 0
new g_ScoreT = 0

new g_pColY
new const DETAILS_MENU[] = "StatsPlayerWeapons"
new g_Lines[33]     // lines in the last box sent to each player (read by hotkeys_hud)
new bool:g_Hidden[33]   // player pressed O: kill stats (and the key list) hidden

new g_pWeapons          // amx_weapons_on: 0 = the J menu is off (checkbox in Create Server > Game tab)

public plugin_init() {
    register_plugin("Stats", "1.7", "Author")

    g_pColY = register_cvar("amx_hudcol_y", "0.20")
    g_pWeapons = register_cvar("amx_weapons_on", "1")
    cscz_read_menu_choice("amx_weapons_on", g_pWeapons, register_cvar("amx_weapons_seen", ""))

    register_event("DeathMsg", "event_deathmsg", "a")
    register_event("TeamScore", "event_team_score", "a")
    register_clcmd("data_toggle", "cmd_data_toggle")   // O, bound in czero_addon/userconfig.cfg
    register_clcmd("weapons_table", "cmd_weapons_table")   // J, bound in czero_addon/userconfig.cfg
    register_menucmd(register_menuid(DETAILS_MENU), MENU_KEY_9 | MENU_KEY_0, "details_menu_key")
    register_event("TextMsg", "event_game_restart", "a", "2=#Game_Commencing", "2=#Game_will_restart_in")

    // Refresh the box every second (and shortly after every death)
    set_task(1.0, "refresh_hud", TASK_REFRESH, _, _, "b")
}

// Used by hotkeys_hud.amxx (via callfunc) to place the key list right below this box.
// "data_toggle" (bound to O): each player hides / shows their own kill stats and key list.
public cmd_data_toggle(id) {
    if (id < 1 || id > 32 || !is_user_connected(id)) return PLUGIN_HANDLED
    g_Hidden[id] = !g_Hidden[id]
    refresh_hud()
    return PLUGIN_HANDLED
}

// Used by hotkeys_hud.amxx (via callfunc): 1 = this player has hidden the data.
public stats_hidden(id) {
    return (id >= 1 && id <= 32 && g_Hidden[id]) ? 1 : 0
}

public stats_lines(id) {
    return (id >= 1 && id <= 32) ? g_Lines[id] : 0
}

public client_disconnected(id) {
    g_Lines[id] = 0
    g_Hidden[id] = false
    g_PlayerHeadshots[id] = 0
    clear_weapons(id)
}

clear_weapons(id) {
    for (new w = 0; w < NUM_WEAPONS; w++) g_WeaponKills[id][w] = 0
}

public event_game_restart() {
    for (new i = 1; i <= 32; i++) {
        g_PlayerHeadshots[i] = 0
        clear_weapons(i)
    }
}

public event_team_score() {
    new team[32]
    read_data(1, team, charsmax(team))   // "CT" or "TERRORIST"
    new score = read_data(2)
    if (equal(team, "CT")) g_ScoreCT = score
    else if (equal(team, "TERRORIST")) g_ScoreT = score
}

public event_deathmsg() {
    new attacker = read_data(1)
    new victim = read_data(2)

    // update the enemies-alive count quickly
    remove_task(TASK_REFRESH + 1)
    set_task(0.1, "refresh_hud", TASK_REFRESH + 1)

    // Ignore world deaths, suicides and team kills (the scoreboard subtracts them)
    if (attacker < 1 || attacker > 32 || attacker == victim) return
    if (get_user_team(attacker) == get_user_team(victim)) return

    if (read_data(3) == 1) {
        g_PlayerHeadshots[attacker]++
    }

    new weapon[32]
    read_data(4, weapon, charsmax(weapon))
    new w = NUM_WEAPONS - 1                    // "other"
    for (new k = 0; k < NUM_WEAPONS - 1; k++) {
        if (equali(weapon, g_WeaponName[k])) { w = k; break; }
    }
    g_WeaponKills[attacker][w]++
}

// Headshots as a percentage of kills (rounded). Kills can be 0 or negative (team kills,
// suicides), and can be lower than headshots, so keep the result between 0 and 100.
hs_percent(headshots, kills) {
    if (kills <= 0) return 0
    new pct = (headshots * 100 + kills / 2) / kills
    return pct > 100 ? 100 : pct
}

// The headshot part, the same for everyone. Returns its length.
build_kill_stats(msg[], maxlen) {
    new players[32], num
    get_players(players, num, "e", "CT")

    new totalKills = 0, totalHS = 0
    for (new j = 0; j < num; j++) {
        new id = players[j]
        totalKills += get_user_frags(id)
        totalHS += g_PlayerHeadshots[id]
    }

    new name[32], len = 0

    if (totalKills > 0 || totalHS > 0) {
        len += formatex(msg[len], maxlen - len, "== %d τιμπες συνολικά, %d κιλς (%d%%) ==^n", totalHS, totalKills, hs_percent(totalHS, totalKills))
        for (new j = 0; j < num; j++) {
            new id = players[j]
            new frags = get_user_frags(id)
            if (frags != 0 || g_PlayerHeadshots[id] > 0) {
                get_user_name(id, name, charsmax(name))
                len += formatex(msg[len], maxlen - len, "%s: %d τίμπες,%d κιλς (%d%%)^n", name, g_PlayerHeadshots[id], frags, hs_percent(g_PlayerHeadshots[id], frags))
            }
        }
    }

    return len
}

// Your own kills per weapon, one weapon per line, most kills first. Returns its length.
build_own_weapons(id, msg[], maxlen) {
    new len = 0, used[NUM_WEAPONS]
    for (;;) {
        new best = -1
        for (new w = 0; w < NUM_WEAPONS; w++) {
            if (!used[w] && g_WeaponKills[id][w] > 0 && (best < 0 || g_WeaponKills[id][w] > g_WeaponKills[id][best])) best = w
        }
        if (best < 0) break
        used[best] = 1
        if (!len) len += formatex(msg[len], maxlen - len, "== Όπλα ==^n")
        len += formatex(msg[len], maxlen - len, "%s %d^n", g_WeaponShow[best], g_WeaponKills[id][best])
    }
    return len
}

total_kills(id) {
    new total = 0
    for (new w = 0; w < NUM_WEAPONS; w++) total += g_WeaponKills[id][w]
    return total
}

// "weapons_table" (bound to J): a menu with every player (both teams, bots too), most kills first.
// Picking one shows that player's kills per weapon, one weapon per line.
public cmd_weapons_table(id) {
    if (id < 1 || id > 32 || !is_user_connected(id)) return PLUGIN_HANDLED
    if (!get_pcvar_num(g_pWeapons)) {
        client_print(id, print_center, "Player Weapons: Off")
        return PLUGIN_HANDLED
    }

    new players[32], num
    get_players(players, num)
    // most kills first
    for (new a = 0; a < num; a++) {
        for (new b = a + 1; b < num; b++) {
            if (total_kills(players[b]) > total_kills(players[a])) {
                new tmp = players[a]; players[a] = players[b]; players[b] = tmp
            }
        }
    }

    new menu = menu_create("Kills per weapon: pick a player", "weapons_menu_pick")
    new name[32], item[64], info[8], shown = 0
    for (new j = 0; j < num; j++) {
        new p = players[j]
        new team = get_user_team(p)
        if (team != 1 && team != 2) continue
        get_user_name(p, name, charsmax(name))
        formatex(item, charsmax(item), "%s%s \y(%d)", team == 2 ? "[CT] " : "[T] ", name, total_kills(p))
        num_to_str(get_user_userid(p), info, charsmax(info))
        menu_additem(menu, item, info)
        shown++
    }
    if (!shown) {
        menu_destroy(menu)
        client_print(id, print_center, "No players yet.")
        return PLUGIN_HANDLED
    }
    menu_display(id, menu, 0)
    return PLUGIN_HANDLED
}

public weapons_menu_pick(id, menu, item) {
    if (item == MENU_EXIT) { menu_destroy(menu); return PLUGIN_HANDLED; }
    new info[8], access, callback
    menu_item_getinfo(menu, item, access, info, charsmax(info), _, _, callback)
    menu_destroy(menu)

    // find the player by userid (the slot may have changed while the menu was open)
    new userid = str_to_num(info), p = 0
    for (new i = 1; i <= 32; i++) {
        if (is_user_connected(i) && get_user_userid(i) == userid) { p = i; break; }
    }
    if (!p) { client_print(id, print_center, "That player has left."); return PLUGIN_HANDLED; }
    show_player_weapons(id, p)
    return PLUGIN_HANDLED
}

// A plain text menu, not show_motd(): the game crashed (15 s after joining) when this opened a MOTD
// window. A menu holds 512 bytes, so the list stops with "..." if it ever gets that long.
show_player_weapons(id, p) {
    new name[32], text[512], len = 0
    get_user_name(p, name, charsmax(name))
    new total = total_kills(p)
    len += formatex(text[len], charsmax(text) - len, "\y%s%s^n\wKills: %d   Headshots: %d^n^n",
        get_user_team(p) == 2 ? "[CT] " : "[T] ", name, total, g_PlayerHeadshots[p])
    if (!total) {
        len += formatex(text[len], charsmax(text) - len, "No kills yet.^n")
    } else {
        new used[NUM_WEAPONS]
        for (;;) {
            new best = -1
            for (new w = 0; w < NUM_WEAPONS; w++) {
                if (!used[w] && g_WeaponKills[p][w] > 0 && (best < 0 || g_WeaponKills[p][w] > g_WeaponKills[p][best])) best = w
            }
            if (best < 0) break
            if (len > charsmax(text) - 70) {       // keep room for the key lines below
                len += formatex(text[len], charsmax(text) - len, "...^n")
                break
            }
            used[best] = 1
            len += formatex(text[len], charsmax(text) - len, "%s   %d^n", g_WeaponShow[best], g_WeaponKills[p][best])
        }
    }
    len += formatex(text[len], charsmax(text) - len, "^n\y9.\w Back^n\y0.\w Exit")
    show_menu(id, MENU_KEY_9 | MENU_KEY_0, text, -1, DETAILS_MENU)
}

public details_menu_key(id, key) {
    if (key == 8) cmd_weapons_table(id)     // key 9 = back to the player list
    return PLUGIN_HANDLED
}

public refresh_hud() {
    // enemies alive per team
    new alive[32], alive_count, numT = 0, numCT = 0
    get_players(alive, alive_count, "a")
    for (new j = 0; j < alive_count; j++) {
        new team = get_user_team(alive[j])
        if (team == 1) numT++
        else if (team == 2) numCT++
    }

    new kills[400]
    new klen = build_kill_stats(kills, charsmax(kills))

    new Float:y = get_pcvar_float(g_pColY)
    new humans[32], count
    get_players(humans, count, "c")   // humans only, bots do not need a HUD

    for (new j = 0; j < count; j++) {
        new id = humans[j]
        new msg[512], len = 0
        new team = get_user_team(id)
        if (team == 1) {
            len += formatex(msg[len], charsmax(msg) - len, "Πόσες νίκις έχομι: %d^nΖωντανοί Μπαλαμοί: %d^n", g_ScoreT, numCT)
        } else if (team == 2) {
            len += formatex(msg[len], charsmax(msg) - len, "Πόσες νίκις έχομι: %d^nΖωντανοί Γιούφτοι: %d^n", g_ScoreCT, numT)
        }
        if (g_Hidden[id]) {
            if (len > 0) len += formatex(msg[len], charsmax(msg) - len, "^n")
            len += formatex(msg[len], charsmax(msg) - len, "Press O to show data^n")
        } else {
            if (klen > 0) {
                if (len > 0) len += formatex(msg[len], charsmax(msg) - len, "^n")
                len += formatex(msg[len], charsmax(msg) - len, "%s", kills)
            }
            // your own kills per weapon (the whole team's table is on J)
            new own[300]
            if (build_own_weapons(id, own, charsmax(own)) > 0) {
                if (len > 0) len += formatex(msg[len], charsmax(msg) - len, "^n")
                len += formatex(msg[len], charsmax(msg) - len, "%s", own)
            }
        }
        new lines = 0
        for (new k = 0; k < len; k++) if (msg[k] == '^n') lines++
        g_Lines[id] = lines
        if (len > 0) {
            set_hudmessage(0, 255, 0, HUD_COL_X, y, 0, 0.0, 1.1, 0.0, 0.0, HUD_CHANNEL)
            show_hudmessage(id, "%s", msg)
        }
    }
}
