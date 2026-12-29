#include <amxmodx>
#include <cstrike>
#include <fun>
#include <cscz_menu>

// Headshot streak: headshots on enemies are counted until the player dies, also across rounds.
//   2 in a row: +500$     3: +25 health (also above 100)
//   5: everyone reads "... ΔΕΝ ΠΑΙΖΕΤΑΙ" and the player glows gold until he dies
// Kills without a headshot neither count nor break it. Human players only. Bonus rounds (round_modes)
// are left out completely: nothing counts, and dying in one keeps the streak.
//
//   amx_streak  1 = on, 0 = off (the checkbox in Create Server > Game tab)

#define MONEY_AT   2
#define MONEY      500
#define HEALTH_AT  3
#define HEALTH     25
#define LEGEND_AT  5
#define MAX_MONEY  16000
#define GLOW       20
#define TASK_GLOW  6900

new g_pOn
new g_Streak[33]
new bool:g_Bonus

public plugin_init() {
    register_plugin("Headshot Streak", "1.0", "Author")
    g_pOn = register_cvar("amx_streak", "1")
    cscz_read_menu_choice("amx_streak", g_pOn, register_cvar("amx_streak_seen", ""))
    register_event("HLTV", "event_new_round", "a", "1=0", "2=0")
    register_event("TextMsg", "event_restart", "a", "2=#Game_Commencing", "2=#Game_will_restart_in")
    register_event("DeathMsg", "event_death", "a")
}

public client_putinserver(id) g_Streak[id] = 0
public client_disconnected(id) g_Streak[id] = 0

public event_restart() {
    for (new i = 1; i <= 32; i++) end_streak(i)
}

// round_modes comes before this plugin in plugins.ini, so it already knows what kind of round this is
public event_new_round() {
    g_Bonus = cscz_is_bonus_round()
    remove_task(TASK_GLOW)
    set_task(1.0, "glow_again", TASK_GLOW)      // in case spawning took the glow away
}

public glow_again() {
    for (new i = 1; i <= 32; i++) if (g_Streak[i] >= LEGEND_AT && is_user_alive(i)) glow(i)
}

glow(id) set_user_rendering(id, kRenderFxGlowShell, 255, 200, 0, kRenderNormal, GLOW)

end_streak(id) {
    if (g_Streak[id] >= LEGEND_AT && is_user_connected(id)) set_user_rendering(id)
    g_Streak[id] = 0
}

public event_death() {
    if (g_Bonus) return
    new killer = read_data(1), victim = read_data(2)
    if (victim >= 1 && victim <= 32) end_streak(victim)

    if (!get_pcvar_num(g_pOn) || !read_data(3)) return
    if (killer < 1 || killer > 32 || killer == victim || !is_user_connected(victim)) return
    if (!is_user_alive(killer) || is_user_bot(killer)) return
    if (cs_get_user_team(killer) == cs_get_user_team(victim)) return

    switch (++g_Streak[killer]) {
        case MONEY_AT: {
            cs_set_user_money(killer, min(cs_get_user_money(killer) + MONEY, MAX_MONEY))
            show_gift(killer, "+500$")
        }
        case HEALTH_AT: {
            set_user_health(killer, get_user_health(killer) + HEALTH)
            show_gift(killer, "+25 ζωή")
        }
        case LEGEND_AT: {
            glow(killer)
            new name[32]
            get_user_name(killer, name, charsmax(name))
            set_dhudmessage(255, 200, 0, -1.0, 0.17, 0, 0.0, 4.0, 0.2, 0.8)
            show_dhudmessage(0, "Ο %s ΔΕΝ ΠΑΙΖΕΤΑΙ!", name)
        }
    }
}

show_gift(id, const gift[]) {
    set_dhudmessage(255, 200, 0, -1.0, 0.43, 0, 0.0, 2.0, 0.1, 0.6)
    show_dhudmessage(id, "%d τίμπες στη σειρά! %s", g_Streak[id], gift)
}
