#include <amxmodx>
#include <cstrike>
#include <engine>
#include <fakemeta>
#include <fun>
#include <hamsandwich>

// Round modes ("Σαψαλικο mode"): after every few normal rounds comes a bonus round with special rules.
//
// A bonus round doesn't touch anyone's gear: what each player carries into it (guns, clips, ammo,
// grenades, armor, kit, night vision) is remembered and given back in the round after it, whether
// they survived the bonus round or not. So nothing can be bought in it, and nobody has a knife.
//
// The CTs can only gain from it: their win counts as usual, a terrorist win doesn't give a point.
//
// Chosen in the game's Create Server screen (Game tab), before the map starts:
//   amx_saps   0 = off, otherwise 9 + mode * 4 + how often (1-8 were modes that no longer exist = off):
//     mode       0 = 1 HP + grenades only, 1 = 1 HP + random pistol
//     how often  0 = after 2 normal rounds, 1 = after 3, 2 = after 5, 3 = after 10
// One setting, because that screen can't gray out a second list while the mode is off.
// It can also be changed in the console; it counts from the next round.
//
// The screen saves its choices to czero/settings.scr just before it starts the map. The very first
// time, this plugin's cvars don't exist yet when the game sends them, so the plugin reads the file
// itself whenever it has changed since the last time it looked. The entries in that file (menu
// texts, choices) come from mod_pack/server_options.scr; keep the numbers there and here the same.

#define SETTINGS_FILE "settings.scr"

// what a mode does
#define M_HP1     (1<<0)
#define M_NADES   (1<<1)
#define M_PISTOL  (1<<2)
#define M_WEAPONS (M_NADES | M_PISTOL)

#define FIRST_CHOICE 9      // amx_saps of the first mode with the first frequency
new const g_Name[][] = { "1HP + Μόνο μπόμπες", "1HP + Τυχαίο πιστόλι" }
new const g_Rules[] = { M_HP1 | M_NADES, M_HP1 | M_PISTOL }
new const g_Every[] = { 2, 3, 5, 10 }

// "1HP + random pistol": everyone gets their own, with this much spare ammo
new const g_PistolName[][] = { "weapon_usp", "weapon_glock18", "weapon_deagle", "weapon_p228", "weapon_elite", "weapon_fiveseven" }
new const g_PistolId[] = { CSW_USP, CSW_GLOCK18, CSW_DEAGLE, CSW_P228, CSW_ELITE, CSW_FIVESEVEN }
new const g_PistolAmmo[] = { 48, 80, 35, 52, 120, 60 }

#define NADE_REFILL 0.4     // in grenade rounds: how often the grenades are topped up (seconds)

// CZ bots don't throw grenades as their only weapon, so in grenade rounds this plugin aims and
// throws for them: at the nearest enemy they can see, every THROW_MIN to THROW_MAX seconds.
#define THROW_MIN   1.8
#define THROW_MAX   3.4
#define THROW_RANGE 1200.0
#define PIN_TIME    0.2     // how long the fire button is held; the grenade leaves on release
#define PISTOL_BITS ((1<<CSW_USP) | (1<<CSW_GLOCK18) | (1<<CSW_DEAGLE) | (1<<CSW_P228) | (1<<CSW_ELITE) | (1<<CSW_FIVESEVEN))
#define NADES_BITS  ((1<<CSW_HEGRENADE) | (1<<CSW_FLASHBANG) | (1<<CSW_SMOKEGRENADE))

#define TASK_APPLY  6300
#define TASK_SHOW   6400
#define TASK_REFILL 6500
#define TASK_SCORE  6600

new g_pMode, g_pSeen
new g_Normal                // normal rounds played since the last bonus round
new g_Now                   // rules of the round being played, 0 = a normal round
new g_ScoreT                // terrorist round wins
new Float:g_LostAt          // when the terrorists won a bonus round
new g_msgTeamScore
new g_Pistol[33]            // CSW_ id of this round's random pistol, 0 = not picked yet
new bool:g_Applied[33]      // this player has been set up for the current bonus round
new bool:g_BotsHooked

// gear carried into the bonus round
new bool:g_Saved[33]
new g_SavWeapons[33], g_SavClip[33][32], g_SavAmmo[33][32], g_SavSilenced[33]
new g_SavArmor[33], CsArmorType:g_SavArmorType[33], bool:g_SavKit[33], bool:g_SavNvg[33], bool:g_SavShield[33]

// bots in grenade rounds
new bool:g_IsBot[33], g_Target[33], Float:g_NextLook[33], Float:g_NextThrow[33]

public plugin_init() {
    register_plugin("Round Modes", "4.0", "Author")
    g_pMode = register_cvar("amx_saps", "0")
    g_pSeen = register_cvar("amx_saps_seen", "")        // time of the settings file read last

    register_event("HLTV", "event_new_round", "a", "1=0", "2=0")
    register_event("TextMsg", "event_restart", "a", "2=#Game_Commencing", "2=#Game_will_restart_in")

    register_event("TeamScore", "event_team_score", "a")
    g_msgTeamScore = get_user_msgid("TeamScore")
    register_message(get_user_msgid("TextMsg"), "msg_text")
    register_message(get_user_msgid("SendAudio"), "msg_audio")

    RegisterHam(Ham_Spawn, "player", "fw_spawn_post", 1)
    RegisterHam(Ham_AddPlayerItem, "player", "fw_additem_pre", 0)
    // guns lying on the ground
    RegisterHam(Ham_Touch, "weaponbox", "fw_touch_gun", 0)
    RegisterHam(Ham_Touch, "armoury_entity", "fw_touch_gun", 0)
    RegisterHam(Ham_Touch, "weapon_shield", "fw_touch_gun", 0)

    register_forward(FM_CmdStart, "fw_cmdstart")
    register_clcmd("drop", "cmd_drop")
    set_task(NADE_REFILL, "refill_nades", TASK_REFILL, _, _, "b")
    read_menu_choice()
}

// CZ bots are a separate kind of player: hook them too, once, on the first bot (see lifesteal).
public client_putinserver(id) {
    g_Applied[id] = false
    g_Saved[id] = false
    g_Pistol[id] = 0
    g_Target[id] = 0
    g_IsBot[id] = is_user_bot(id) != 0
    if (!g_BotsHooked && is_user_bot(id)) set_task(0.1, "hook_bots", id)
}

public hook_bots(id) {
    if (g_BotsHooked || !is_user_connected(id) || !pev_valid(id)) return
    RegisterHamFromEntity(Ham_Spawn, id, "fw_spawn_post", 1)
    RegisterHamFromEntity(Ham_AddPlayerItem, id, "fw_additem_pre", 0)
    g_BotsHooked = true
    // bots that spawned before the hook existed
    for (new i = 1; i <= 32; i++) if (is_user_alive(i) && is_user_bot(i)) plan_apply(i)
}

public client_disconnected(id) {
    remove_task(id + TASK_APPLY)
    g_Saved[id] = false
    g_IsBot[id] = false
}

// ---------------------------------------------------------------- the choice made in the menu

read_menu_choice() {
    if (!file_exists(SETTINGS_FILE)) return
    new time[16], seen[16]
    num_to_str(GetFileTime(SETTINGS_FILE, FileTime_LastChange), time, charsmax(time))
    get_pcvar_string(g_pSeen, seen, charsmax(seen))
    if (equal(time, seen)) return               // same map start as before: keep console changes
    set_pcvar_string(g_pSeen, time)

    new file = fopen(SETTINGS_FILE, "rt")
    if (!file) return
    new line[128], bool:found = false
    while (!feof(file)) {
        fgets(file, line, charsmax(line))
        trim(line)
        if (equal(line, "^"amx_saps^"")) found = true
        else if (found && equal(line, "{ ^"", 3)) {      // the chosen value: { "2.000000" }
            set_pcvar_num(g_pMode, str_to_num(line[3]))
            break
        }
    }
    fclose(file)
}

// ---------------------------------------------------------------- rounds

public event_restart() {
    g_Normal = 0
    arrayset(g_Saved, false, sizeof(g_Saved))       // everyone starts from zero
}

public event_new_round() {
    g_Now = 0
    arrayset(g_Pistol, 0, sizeof(g_Pistol))
    arrayset(g_Applied, false, sizeof(g_Applied))
    arrayset(g_Target, 0, sizeof(g_Target))
    new choice = get_pcvar_num(g_pMode) - FIRST_CHOICE
    if (choice >= 0 && choice < sizeof(g_Rules) * sizeof(g_Every) && g_Normal >= g_Every[choice % sizeof(g_Every)]) {
        g_Normal = 0
        new data[1]
        data[0] = choice / sizeof(g_Every)
        g_Now = g_Rules[data[0]]
        remove_task(TASK_SHOW)
        set_task(0.6, "show_mode", TASK_SHOW, data, sizeof(data))
    } else {
        g_Normal++
    }
    // players normally spawn right after this; anyone already alive is set up from here
    for (new id = 1; id <= 32; id++) if (is_user_alive(id)) plan_apply(id)
}

// ---------------------------------------------------------------- a lost bonus round

// The game adds the point, sends the scores and then shows "Terrorists Win!", all at once.
public event_team_score() {
    new team[12]
    read_data(1, team, charsmax(team))
    if (!equal(team, "TERRORIST")) return
    new score = read_data(2)
    // the game's own counter must show the same number, or it isn't touched
    if (g_Now && score == g_ScoreT + 1 && get_gamerules_int("CHalfLifeMultiplay", "m_iNumTerroristWins") == score) {
        set_gamerules_int("CHalfLifeMultiplay", "m_iNumTerroristWins", g_ScoreT)
        g_LostAt = get_gametime()
        remove_task(TASK_SHOW)
        set_task(0.1, "after_loss", TASK_SCORE)
        return
    }
    g_ScoreT = score
}

// The right score for the scoreboard and the other plugins (emessage: they see it too).
public after_loss() {
    emessage_begin(MSG_ALL, g_msgTeamScore)
    ewrite_string("TERRORIST")
    ewrite_short(g_ScoreT)
    emessage_end()
    set_dhudmessage(255, 60, 40, -1.0, 0.25, 0, 0.0, 4.0, 0.2, 0.8)
    show_dhudmessage(0, "Αχρηστοι...")
}

// ... instead of the game's own text and voice for a terrorist win
public msg_text() {
    if (!g_LostAt || get_gametime() != g_LostAt || get_msg_arg_int(1) != print_center) return PLUGIN_CONTINUE
    new text[32]
    get_msg_arg_string(2, text, charsmax(text))
    if (equal(text, "#Terrorists_Win") || equal(text, "#Target_Bombed") || equal(text, "#Hostages_Not_Rescued")
        || equal(text, "#Terrorists_Escaped") || equal(text, "#VIP_Assassinated") || equal(text, "#VIP_Not_Escaped")) return PLUGIN_HANDLED
    return PLUGIN_CONTINUE
}

public msg_audio() {
    if (!g_Now || get_msg_args() < 2) return PLUGIN_CONTINUE
    new code[32]
    get_msg_arg_string(2, code, charsmax(code))
    return equal(code, "%!MRAD_terwin") ? PLUGIN_HANDLED : PLUGIN_CONTINUE
}

public show_mode(const data[]) {
    set_dhudmessage(255, 170, 0, -1.0, 0.25, 0, 0.0, 4.0, 0.2, 0.8)
    show_dhudmessage(0, "ΣΑΨΑΛΙΚΟ MODE: %s", g_Name[data[0]])
}

public fw_spawn_post(id) {
    if (is_user_alive(id)) plan_apply(id)
    return HAM_IGNORED
}

// a moment later, when the game has finished handing out the pistol and the bomb
plan_apply(id) {
    remove_task(id + TASK_APPLY)
    set_task(0.2, "apply_mode", id + TASK_APPLY)
}

public apply_mode(taskid) {
    new id = taskid - TASK_APPLY
    if (!is_user_alive(id)) return

    // max health too: life steal never heals above it, and the undead script ignores such players
    new bool:hp1 = (g_Now & M_HP1) != 0
    new Float:max_health
    pev(id, pev_max_health, max_health)
    if (hp1) {
        set_pev(id, pev_max_health, 1.0)
        set_user_health(id, 1)
        set_user_godmode(id, 0)             // never undead in a 1 HP round (last_breath)
    } else if (max_health < 100.0) {
        set_pev(id, pev_max_health, 100.0)
        if (get_user_health(id) < 100) set_user_health(id, 100)
    }

    if (g_Now) {
        if (g_Applied[id]) return
        save_gear(id)
        g_Applied[id] = true            // from here on nothing forbidden can be picked up
        // the new weapon first, then the others go: hands are never empty
        if (g_Now & M_NADES) give_gun(id, "weapon_hegrenade", CSW_HEGRENADE, 2)
        if (g_Now & M_PISTOL) {
            new n = random(sizeof(g_PistolId))
            g_Pistol[id] = g_PistolId[n]
            give_gun(id, g_PistolName[n], g_PistolId[n], g_PistolAmmo[n])
        }
        take_guns(id, false)
        g_NextThrow[id] = get_gametime() + random_float(1.0, THROW_MAX)
    } else if (g_Saved[id]) {
        give_gear_back(id)
    }
}

// Nobody may end up empty-handed (there is no knife and nothing can be picked up): grenades and spare
// pistol ammo never run out, and whoever has lost the weapon of the round gets it back.
public refill_nades() {
    if (!(g_Now & M_WEAPONS)) return
    for (new id = 1; id <= 32; id++) {
        if (!g_Applied[id] || !is_user_alive(id)) continue
        if (g_Now & M_NADES) keep_gun(id, "weapon_hegrenade", CSW_HEGRENADE, 2)
        for (new n = 0; n < sizeof(g_PistolId); n++) {
            if (g_PistolId[n] == g_Pistol[id]) keep_gun(id, g_PistolName[n], g_PistolId[n], g_PistolAmmo[n])
        }
    }
}

keep_gun(id, const name[], weapon, ammo) {
    if (!user_has_weapon(id, weapon)) { give_gun(id, name, weapon, ammo); return; }
    if (cs_get_user_bpammo(id, weapon) < ammo) cs_set_user_bpammo(id, weapon, ammo)
    new held = get_user_weapon(id)
    if (held != weapon && held != CSW_C4) engclient_cmd(id, name)       // C4: let them plant
}

// G: the weapon of the round can't be thrown away, only the bomb.
public cmd_drop(id) {
    if (!(g_Now & M_WEAPONS) || !is_user_alive(id) || !g_Applied[id]) return PLUGIN_CONTINUE
    new what[24]
    read_argv(1, what, charsmax(what))
    if (equal(what, "weapon_c4") || (!what[0] && get_user_weapon(id) == CSW_C4)) return PLUGIN_CONTINUE
    client_print(id, print_center, "Στη bonus γύρα δεν πετάς το όπλο σου")
    return PLUGIN_HANDLED
}

// ---------------------------------------------------------------- bots throwing grenades

public fw_cmdstart(id, uc) {
    if (!(g_Now & M_NADES) || id < 1 || id > 32 || !g_IsBot[id] || !g_Applied[id]) return FMRES_IGNORED
    if (!is_user_alive(id) || get_user_weapon(id) == CSW_C4) return FMRES_IGNORED      // planting the bomb

    new Float:now = get_gametime()
    if (now >= g_NextLook[id]) {
        g_NextLook[id] = now + 0.25
        g_Target[id] = nearest_enemy(id)
    }

    // the bot's own idea of firing is ignored: only our throws count
    new buttons = get_uc(uc, UC_Buttons) & ~(IN_ATTACK | IN_ATTACK2)
    new target = g_Target[id]
    new bool:throwing = now >= g_NextThrow[id]
    if (target && is_user_alive(target) && (throwing || now > g_NextThrow[id] - 0.4)) {
        new Float:angles[3]
        throw_angles(id, target, angles)
        set_uc(uc, UC_ViewAngles, angles)
        set_pev(id, pev_v_angle, angles)
    }
    if (throwing) {
        if (now < g_NextThrow[id] + PIN_TIME) {
            if (target) buttons |= IN_ATTACK
            else g_NextThrow[id] = now + 0.3                // nobody in sight: try again soon
        }
        // keep aiming until the grenade has left the hand (0.5 s after the pin), then rest
        else if (now > g_NextThrow[id] + 0.7) g_NextThrow[id] = now + random_float(THROW_MIN, THROW_MAX)
    }
    set_uc(uc, UC_Buttons, buttons)
    return FMRES_HANDLED
}

nearest_enemy(id) {
    new best = 0, Float:bestDist = THROW_RANGE
    new Float:eyes[3], Float:ofs[3], Float:pos[3], Float:fraction
    pev(id, pev_origin, eyes)
    pev(id, pev_view_ofs, ofs)
    eyes[2] += ofs[2]
    new CsTeams:team = cs_get_user_team(id)
    for (new i = 1; i <= 32; i++) {
        if (i == id || !is_user_alive(i) || cs_get_user_team(i) == team) continue
        pev(i, pev_origin, pos)
        new Float:dist = get_distance_f(eyes, pos)
        if (dist >= bestDist) continue
        engfunc(EngFunc_TraceLine, eyes, pos, IGNORE_MONSTERS, id, 0)
        get_tr2(0, TR_flFraction, fraction)
        if (fraction < 1.0) continue
        best = i
        bestDist = dist
    }
    return best
}

// Where to look so that the grenade lands at the target. The game throws 10 degrees higher than the
// player looks, at up to 750 units/s, and grenades fall with 0.55 of normal gravity.
throw_angles(id, target, Float:angles[3]) {
    new Float:from[3], Float:to[3], Float:d[3]
    pev(id, pev_origin, from)
    pev(target, pev_origin, to)
    from[2] += 17.0
    for (new k = 0; k < 3; k++) d[k] = to[k] - from[k]
    new Float:flat = floatsqroot(d[0] * d[0] + d[1] * d[1])
    if (flat < 1.0) flat = 1.0
    new Float:time = floatmin(flat / 620.0, 1.4)
    new Float:rise = floatatan2(d[2] + 220.0 * time * time, flat, degrees)    // degrees upwards
    new Float:pitch = -rise + 10.0
    pitch *= (pitch < 0.0) ? 1.125 : 0.9
    angles[0] = floatclamp(pitch, -80.0, 80.0)
    angles[1] = floatatan2(d[1], d[0], degrees)
    angles[2] = 0.0
}

// ---------------------------------------------------------------- weapons

bool:allowed(id, weapon) {
    if (weapon == CSW_C4) return true
    if (weapon == CSW_KNIFE) return false
    if (weapon == CSW_HEGRENADE) return (g_Now & M_NADES) != 0
    return weapon == g_Pistol[id]
}

give_gun(id, const name[], weapon, ammo) {
    if (!user_has_weapon(id, weapon)) give_item(id, name)
    cs_set_user_bpammo(id, weapon, ammo)
    engclient_cmd(id, name)
}

save_gear(id) {
    new weapons[32], num, name[24]
    get_user_weapons(id, weapons, num)
    g_SavWeapons[id] = 0
    g_SavSilenced[id] = 0
    for (new i = 0; i < num; i++) {
        new w = weapons[i]
        if (w == CSW_C4) continue
        g_SavWeapons[id] |= 1 << w
        g_SavAmmo[id][w] = (w == CSW_KNIFE) ? 0 : cs_get_user_bpammo(id, w)
        get_weaponname(w, name, charsmax(name))
        new ent = find_ent_by_owner(-1, name, id)
        g_SavClip[id][w] = ent ? cs_get_weapon_ammo(ent) : -1
        if (ent && (w == CSW_M4A1 || w == CSW_USP) && cs_get_weapon_silen(ent)) g_SavSilenced[id] |= 1 << w
    }
    g_SavArmor[id] = cs_get_user_armor(id, g_SavArmorType[id])
    g_SavKit[id] = cs_get_user_defuse(id) != 0
    g_SavNvg[id] = cs_get_user_nvg(id) != 0
    g_SavShield[id] = cs_get_user_shield(id) != 0
    g_Saved[id] = true
}

give_gear_back(id) {
    g_Saved[id] = false
    take_guns(id, true)
    give_item(id, "weapon_knife")
    if (g_SavShield[id]) give_item(id, "weapon_shield")

    new name[24], best = 0
    for (new w = 1; w <= CSW_P90; w++) {
        if (w == CSW_KNIFE || w == CSW_C4 || !(g_SavWeapons[id] & (1 << w))) continue
        get_weaponname(w, name, charsmax(name))
        if (!name[0]) continue
        give_item(id, name)
        cs_set_user_bpammo(id, w, g_SavAmmo[id][w])
        if ((1 << w) & NADES_BITS) continue
        new ent = find_ent_by_owner(-1, name, id)
        if (ent) {
            if (g_SavClip[id][w] >= 0) cs_set_weapon_ammo(ent, g_SavClip[id][w])
            if (g_SavSilenced[id] & (1 << w)) cs_set_weapon_silen(ent, 1, 0)
        }
        if (!best || ((1 << best) & PISTOL_BITS)) best = w      // the big gun if there is one
    }
    if (best) {
        get_weaponname(best, name, charsmax(name))
        engclient_cmd(id, name)
    }
    cs_set_user_armor(id, g_SavArmor[id], g_SavArmorType[id])
    if (g_SavKit[id] && cs_get_user_team(id) == CS_TEAM_CT) cs_set_user_defuse(id, 1)
    if (g_SavNvg[id]) cs_set_user_nvg(id, 1)
}

// Takes the guns that are not allowed (or all of them; never the bomb) one by one (not strip_user_weapons: that also takes the bomb
// and the defuse kit).
take_guns(id, bool:all) {
    if (cs_get_user_shield(id) && (all || (g_Now & M_WEAPONS))) {
        engclient_cmd(id, "drop", "weapon_shield")
        new shield = -1
        while ((shield = find_ent_by_class(shield, "weapon_shield"))) {
            if (entity_get_edict(shield, EV_ENT_owner) == id) { remove_entity(shield); break; }
        }
    }
    new weapons[32], num, name[24], bool:big = false
    get_user_weapons(id, weapons, num)
    for (new i = 0; i < num; i++) {
        if (weapons[i] == CSW_C4 || (!all && allowed(id, weapons[i]))) continue
        get_weaponname(weapons[i], name, charsmax(name))
        new ent = find_ent_by_owner(-1, name, id)
        if (!ent) continue
        if (get_user_weapon(id) == weapons[i]) ExecuteHamB(Ham_Weapon_RetireWeapon, ent)
        if (!ExecuteHamB(Ham_RemovePlayerItem, id, ent)) continue
        set_pev(id, pev_weapons, pev(id, pev_weapons) & ~(1 << weapons[i]))
        ExecuteHamB(Ham_Item_Kill, ent)
        if (weapons[i] != CSW_KNIFE) cs_set_user_bpammo(id, weapons[i], 0)
        if (!((1 << weapons[i]) & (PISTOL_BITS | NADES_BITS | (1 << CSW_KNIFE)))) big = true
    }
    // the game's own "carries a big gun" mark, or the next one can't be bought or picked up
    if (big) set_ent_data(id, "CBasePlayer", "m_bHasPrimary", 0)
}

// No buying in a bonus round: the gear from before it comes back anyway, the money would be lost.
public CS_OnBuyAttempt(id, item) {
    if (!g_Now) return PLUGIN_CONTINUE
    if (!is_user_bot(id)) client_print(id, print_center, "Στη bonus γύρα δεν αγοράζεις")
    return PLUGIN_HANDLED
}

// Any other way a gun could get into a player's hands.
public fw_additem_pre(id, item) {
    if (!g_Now || !g_Applied[id] || !pev_valid(item)) return HAM_IGNORED
    if (allowed(id, cs_get_weapon_id(item))) return HAM_IGNORED
    set_pev(item, pev_flags, pev(item, pev_flags) | FL_KILLME)
    SetHamReturnInteger(0)
    return HAM_SUPERCEDE
}

public fw_touch_gun(ent, id) {
    if (!(g_Now & M_WEAPONS) || id < 1 || id > 32) return HAM_IGNORED
    new model[32]
    pev(ent, pev_model, model, charsmax(model))
    if (equal(model, "models/w_backpack.mdl")) return HAM_IGNORED      // the bomb
    return HAM_SUPERCEDE
}
