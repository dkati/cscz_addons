#include <amxmodx>
#include <cstrike>
#include <fun>
#include <cscz_menu>

// Revenge: the enemy who killed you is remembered for the next round. Kill him in it with a HEADSHOT
// and you gain health, also above 100. Human players only.
// A bonus round (round_modes) doesn't count: the revenge waits for the normal round after it.
//
//   amx_revenge     1 = on, 0 = off (the checkbox in Create Server > Game tab)
//   amx_revenge_hp  50   health gained

#define TASK_REMIND 6800

new g_pOn, g_pHealth
new g_KilledBy[33]      // who killed this player in the round being played
new g_Grudge[33]        // who killed them in the round before: the one to get now
new bool:g_Bonus

public plugin_init() {
    register_plugin("Revenge", "1.1", "Author")
    g_pOn = register_cvar("amx_revenge", "1")
    g_pHealth = register_cvar("amx_revenge_hp", "50")
    cscz_read_menu_choice("amx_revenge", g_pOn, register_cvar("amx_revenge_seen", ""))
    register_event("HLTV", "event_new_round", "a", "1=0", "2=0")
    register_event("TextMsg", "event_restart", "a", "2=#Game_Commencing", "2=#Game_will_restart_in")
    register_event("DeathMsg", "event_death", "a")
}

public client_putinserver(id) forget(id)
public client_disconnected(id) forget(id)

forget(id) {
    g_KilledBy[id] = 0
    g_Grudge[id] = 0
    for (new i = 1; i <= 32; i++) {
        if (g_KilledBy[i] == id) g_KilledBy[i] = 0
        if (g_Grudge[i] == id) g_Grudge[i] = 0
    }
}

public event_restart() {
    arrayset(g_KilledBy, 0, sizeof(g_KilledBy))
    arrayset(g_Grudge, 0, sizeof(g_Grudge))
}

// round_modes comes before this plugin in plugins.ini, so it already knows what kind of round this is
public event_new_round() {
    g_Bonus = is_bonus_round()
    if (g_Bonus) return
    for (new i = 1; i <= 32; i++) {
        g_Grudge[i] = g_KilledBy[i]
        g_KilledBy[i] = 0
    }
    remove_task(TASK_REMIND)
    set_task(1.5, "remind", TASK_REMIND)
}

public remind() {
    new hp = get_pcvar_num(g_pHealth), name[32]
    if (!get_pcvar_num(g_pOn) || hp < 1) return
    for (new i = 1; i <= 32; i++) {
        if (!g_Grudge[i] || !is_user_alive(i) || !is_user_connected(g_Grudge[i])) continue
        get_user_name(g_Grudge[i], name, charsmax(name))
        client_print(i, print_chat, "Εκδίκηση: σε σκότωσε ο %s. Ρίξ' του τίμπα για +%d ζωή.", name, hp)
    }
}

public event_death() {
    if (g_Bonus) return
    new killer = read_data(1), victim = read_data(2)
    if (killer < 1 || killer > 32 || killer == victim || !is_user_connected(killer) || !is_user_connected(victim)) return
    if (cs_get_user_team(killer) == cs_get_user_team(victim)) return

    if (!is_user_bot(victim)) g_KilledBy[victim] = killer

    if (g_Grudge[killer] != victim) return
    g_Grudge[killer] = 0                        // one chance: he is dead now, headshot or not
    new hp = get_pcvar_num(g_pHealth)
    if (!get_pcvar_num(g_pOn) || hp < 1 || !read_data(3) || !is_user_alive(killer)) return
    set_user_health(killer, get_user_health(killer) + hp)
    set_dhudmessage(40, 255, 40, -1.0, 0.38, 0, 0.0, 2.0, 0.1, 0.6)
    show_dhudmessage(killer, "ΕΚΔΙΚΗΣΗ! +%d", hp)
}

bool:is_bonus_round() {
    if (callfunc_begin("bonus_round", "round_modes.amxx") != 1) return false
    return callfunc_end() != 0
}
