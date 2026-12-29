#include <amxmodx>
#include <cstrike>
#include <engine>
#include <fakemeta>
#include <fun>
#include <cscz_menu>

// Surprise box: a bot that dies sometimes leaves a box behind (light blue glow, turning slowly).
// The first human who walks over it gets one of these, all equally likely:
//   +10 health (also above 100), +2000$, all grenades, faster running until the round ends,
//   or "Μαλλιά", which is nothing at all
// At most MAX_BOXES per round; what nobody took disappears with the round. Not in bonus rounds.
//
//   amx_box         1 = on, 0 = off (the checkbox in Create Server > Game tab)
//   amx_box_chance  20   chance (%) that a dead bot leaves one

#define MAX_BOXES  3
#define HEALTH     10
#define MONEY      2000
#define MAX_MONEY  16000
#define SPEED      1.6      // times the weapon's normal speed (knife 250 -> 400); sv_maxspeed in listenserver.cfg is the limit
#define HOVER      10.0     // height above the floor
#define GLOW       20
#define TASK_DROP  7000

#define BOX_CLASS  "cscz_box"
new const BOX_MODEL[] = "models/w_weaponbox.mdl"        // from Half-Life, everyone has it
new const BOX_SOUND[] = "items/gunpickup2.wav"

enum { GIFT_HEALTH, GIFT_MONEY, GIFT_NADES, GIFT_SPEED, GIFT_HAIR, GIFTS }

new g_pOn, g_pChance
new g_Boxes                     // boxes dropped this round
new bool:g_Fast[33]
new Float:g_Normal[33]          // speed the game gave this player
new Float:g_Boosted[33]         // speed we made of it, 0 = nothing changed yet

public plugin_precache() {
    precache_model(BOX_MODEL)
    precache_sound(BOX_SOUND)
}

public plugin_init() {
    register_plugin("Surprise Box", "1.1", "Author")
    g_pOn = register_cvar("amx_box", "1")
    g_pChance = register_cvar("amx_box_chance", "20")
    cscz_read_menu_choice("amx_box", g_pOn, register_cvar("amx_box_seen", ""))
    register_event("HLTV", "event_new_round", "a", "1=0", "2=0")
    register_event("DeathMsg", "event_death", "a")
    register_touch(BOX_CLASS, "player", "touch_box")
    register_forward(FM_PlayerPreThink, "fw_prethink")
}

public client_putinserver(id) forget_speed(id)
public client_disconnected(id) forget_speed(id)

forget_speed(id) {
    g_Fast[id] = false
    g_Boosted[id] = 0.0
}

public event_new_round() {
    g_Boxes = 0
    remove_task(TASK_DROP)
    new ent = -1
    while ((ent = find_ent_by_class(ent, BOX_CLASS))) set_pev(ent, pev_flags, pev(ent, pev_flags) | FL_KILLME)
    for (new i = 1; i <= 32; i++) {
        if (g_Fast[i] && g_Boosted[i] > 0.0 && is_user_alive(i) && get_user_maxspeed(i) == g_Boosted[i]) set_user_maxspeed(i, g_Normal[i])
        forget_speed(i)
    }
}

// ---------------------------------------------------------------- dropping

public event_death() {
    new victim = read_data(2)
    if (victim < 1 || victim > 32 || !is_user_connected(victim)) return
    forget_speed(victim)
    if (!is_user_bot(victim) || !get_pcvar_num(g_pOn) || g_Boxes >= MAX_BOXES || cscz_is_bonus_round()) return
    if (random(100) >= get_pcvar_num(g_pChance)) return
    g_Boxes++
    new Float:origin[3]
    pev(victim, pev_origin, origin)
    set_task(0.3, "drop_box", TASK_DROP, _:origin, 3)       // not in the middle of the game's own work
}

public drop_box(Float:origin[]) {
    // straight down to the floor
    new Float:from[3], Float:to[3], Float:floor[3]
    for (new k = 0; k < 3; k++) from[k] = to[k] = origin[k]
    to[2] -= 4096.0
    engfunc(EngFunc_TraceLine, from, to, IGNORE_MONSTERS, 0, 0)
    get_tr2(0, TR_vecEndPos, floor)
    floor[2] += HOVER

    new ent = create_entity("info_target")
    if (!ent) return
    entity_set_string(ent, EV_SZ_classname, BOX_CLASS)
    entity_set_model(ent, BOX_MODEL)
    entity_set_size(ent, Float:{-16.0, -16.0, -10.0}, Float:{16.0, 16.0, 24.0})
    entity_set_origin(ent, floor)
    entity_set_int(ent, EV_INT_solid, SOLID_TRIGGER)
    entity_set_int(ent, EV_INT_movetype, MOVETYPE_NOCLIP)       // floats; needed for the turning
    entity_set_vector(ent, EV_VEC_avelocity, Float:{0.0, 90.0, 0.0})
    set_rendering(ent, kRenderFxGlowShell, 0, 180, 255, kRenderNormal, GLOW)
    entity_set_origin(ent, floor)                               // again: now the touch area counts
}

// ---------------------------------------------------------------- taking

public touch_box(ent, id) {
    if (!is_user_alive(id) || is_user_bot(id)) return
    new flags = pev(ent, pev_flags)
    if (flags & FL_KILLME) return                               // someone was faster
    set_pev(ent, pev_flags, flags | FL_KILLME)
    emit_sound(id, CHAN_ITEM, BOX_SOUND, VOL_NORM, ATTN_NORM, 0, PITCH_NORM)

    switch (random(GIFTS)) {
        case GIFT_HEALTH: {
            set_user_health(id, get_user_health(id) + HEALTH)
            show_gift(id, "+10 ζωή")
        }
        case GIFT_MONEY: {
            cs_set_user_money(id, min(cs_get_user_money(id) + MONEY, MAX_MONEY))
            show_gift(id, "+2000$")
        }
        case GIFT_NADES: {
            give_nade(id, "weapon_hegrenade", CSW_HEGRENADE, 1)
            give_nade(id, "weapon_flashbang", CSW_FLASHBANG, 2)
            give_nade(id, "weapon_smokegrenade", CSW_SMOKEGRENADE, 1)
            show_gift(id, "Όλες οι βόμβες")
        }
        case GIFT_SPEED: {
            g_Fast[id] = true
            show_gift(id, "Τρέχεις σαν τρελός")
        }
        case GIFT_HAIR: show_gift(id, "Μαλλιά")
    }
}

give_nade(id, const name[], weapon, amount) {
    if (!user_has_weapon(id, weapon)) give_item(id, name)
    if (user_has_weapon(id, weapon)) cs_set_user_bpammo(id, weapon, amount)
}

show_gift(id, const gift[]) {
    set_dhudmessage(0, 200, 255, -1.0, 0.33, 0, 0.0, 2.5, 0.1, 0.6)
    show_dhudmessage(id, "ΚΟΥΤΙ: %s", gift)
}

// The game sets the speed again on every weapon change, zoom and so on: raise each new value once.
public fw_prethink(id) {
    if (id < 1 || id > 32 || !g_Fast[id] || !is_user_alive(id)) return FMRES_IGNORED
    new Float:speed = get_user_maxspeed(id)
    if (speed <= 1.0 || speed == g_Boosted[id]) return FMRES_IGNORED     // 1 = frozen
    g_Normal[id] = speed
    g_Boosted[id] = speed * SPEED
    set_user_maxspeed(id, g_Boosted[id])
    return FMRES_IGNORED
}
