#include <amxmodx>
#include <cstrike>
#include <fun>
#include <cscz_menu>

// Bounty ("Επικηρυγμένος"): every round one random terrorist bot has a price on his head.
// He glows red and his name is shown to the CTs at the start of the round; the CT who kills him with a HEADSHOT gets the
// money. Any other death and the bounty is lost. Not in bonus rounds (round_modes).
//
//   amx_bounty        1 = on, 0 = off (the checkbox in Create Server > Game tab)
//   amx_bounty_money  3000

#define TASK_PICK 6700
#define MAX_MONEY 16000
#define GLOW      20        // thickness of the red glow

new g_pOn, g_pMoney
new g_Wanted        // the bot with the bounty, 0 = nobody

public plugin_init() {
    register_plugin("Bounty", "1.2", "Author")
    g_pOn = register_cvar("amx_bounty", "1")
    g_pMoney = register_cvar("amx_bounty_money", "3000")
    cscz_read_menu_choice("amx_bounty", g_pOn, register_cvar("amx_bounty_seen", ""))

    register_event("HLTV", "event_new_round", "a", "1=0", "2=0")
    register_event("DeathMsg", "event_death", "a")
}

public client_disconnected(id) {
    if (id == g_Wanted) g_Wanted = 0
}

public event_new_round() {
    clear_wanted()          // he may have survived the last round
    remove_task(TASK_PICK)
    set_task(1.0, "pick_wanted", TASK_PICK)     // when everyone has spawned
}

clear_wanted() {
    if (g_Wanted && is_user_connected(g_Wanted)) set_user_rendering(g_Wanted)      // back to normal
    g_Wanted = 0
}

public pick_wanted() {
    if (!get_pcvar_num(g_pOn) || is_bonus_round()) return

    new bots[32], num
    for (new i = 1; i <= 32; i++) {
        if (is_user_alive(i) && is_user_bot(i) && cs_get_user_team(i) == CS_TEAM_T) bots[num++] = i
    }
    if (!num) return
    g_Wanted = bots[random(num)]
    set_user_rendering(g_Wanted, kRenderFxGlowShell, 255, 0, 0, kRenderNormal, GLOW)

    new name[32]
    get_user_name(g_Wanted, name, charsmax(name))
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i) || is_user_bot(i) || cs_get_user_team(i) != CS_TEAM_CT) continue
        set_dhudmessage(255, 170, 0, -1.0, 0.22, 0, 0.0, 5.0, 0.2, 0.8)
        show_dhudmessage(i, "ΕΠΙΚΗΡΥΓΜΕΝΟΣ: %s^nΤίμπα = %d$", name, get_pcvar_num(g_pMoney))
    }
}

public event_death() {
    new killer = read_data(1), victim = read_data(2)
    if (!g_Wanted || victim != g_Wanted) return
    clear_wanted()

    new name[32]
    get_user_name(victim, name, charsmax(name))
    if (killer < 1 || killer > 32 || !is_user_connected(killer) || cs_get_user_team(killer) != CS_TEAM_CT || !read_data(3)) {
        client_print(0, print_chat, "Ο επικηρυγμένος %s πέθανε χωρίς τίμπα. Η αμοιβή χάθηκε.", name)
        return
    }

    new money = get_pcvar_num(g_pMoney), killerName[32]
    cs_set_user_money(killer, min(cs_get_user_money(killer) + money, MAX_MONEY))
    get_user_name(killer, killerName, charsmax(killerName))
    set_dhudmessage(40, 255, 40, -1.0, 0.25, 0, 0.0, 3.0, 0.2, 0.8)
    show_dhudmessage(0, "%s: +%d$ για τον %s!", killerName, money, name)
}

bool:is_bonus_round() {
    if (callfunc_begin("bonus_round", "round_modes.amxx") != 1) return false
    return callfunc_end() != 0
}
