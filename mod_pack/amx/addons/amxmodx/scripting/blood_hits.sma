#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

// Blood that depends on where the bullet lands: a big burst on a headshot, a small one on the legs.
//
//   amx_blood_on    1    0 = the game's normal blood
//   amx_blood_head  22   size of a headshot burst (the game itself never goes above 16)
//   amx_blood_body  9    largest size for chest, stomach and arms
//   amx_blood_legs  3    largest size for the legs
//
// The game sends one "blood sprite" message per bullet, sized by damage. While it handles a hit we
// know the body part (TraceAttack) and change only the size in that message. The pictures are
// sprites/bloodspray.spr and blood.spr (scripts/make_blood.py).
//
// With a helmet the game shows sparks and no blood, so a headshot on an enemy gets its burst from
// here instead. Armor on the chest and arms still means no blood there, as in the normal game.

#define BLOOD_RED   247     // the game's own blood color number
#define PELLET_SIZE 5       // more head hits on the same player at the same moment (shotgun)

new g_pOn, g_pHead, g_pBody, g_pLegs
new g_Spray, g_Drop
new g_HitGroup              // body part of the hit being handled right now, 0 = none
new g_Victim
new bool:g_SawBlood         // the game sent blood for the current hit
new Float:g_LastHead[33]    // when this player last got a head burst
new bool:g_BotsHooked

public plugin_precache() {
    g_Spray = precache_model("sprites/bloodspray.spr")
    g_Drop = precache_model("sprites/blood.spr")
}

public plugin_init() {
    register_plugin("Blood Hits", "1.0", "Author")
    g_pOn = register_cvar("amx_blood_on", "1")
    g_pHead = register_cvar("amx_blood_head", "22")
    g_pBody = register_cvar("amx_blood_body", "9")
    g_pLegs = register_cvar("amx_blood_legs", "3")
    RegisterHam(Ham_TraceAttack, "player", "fw_traceattack_pre", 0)
    RegisterHam(Ham_TraceAttack, "player", "fw_traceattack_post", 1)
    register_message(SVC_TEMPENTITY, "msg_tempentity")
}

// CZ bots are a separate kind of player: hook them too, once, on the first bot (see lifesteal).
public client_putinserver(id) {
    g_LastHead[id] = 0.0
    if (!g_BotsHooked && is_user_bot(id)) set_task(0.1, "hook_bots", id)
}

public hook_bots(id) {
    if (g_BotsHooked || !is_user_connected(id) || !pev_valid(id)) return
    RegisterHamFromEntity(Ham_TraceAttack, id, "fw_traceattack_pre", 0)
    RegisterHamFromEntity(Ham_TraceAttack, id, "fw_traceattack_post", 1)
    g_BotsHooked = true
}

public fw_traceattack_pre(victim, attacker, Float:damage, Float:dir[3], tr, bits) {
    g_HitGroup = 0
    if (!get_pcvar_num(g_pOn) || victim < 1 || victim > 32) return HAM_IGNORED
    g_HitGroup = get_tr2(tr, TR_iHitgroup)
    g_Victim = victim
    g_SawBlood = false
    return HAM_IGNORED
}

public fw_traceattack_post(victim, attacker, Float:damage, Float:dir[3], tr, bits) {
    new hit = g_HitGroup
    g_HitGroup = 0
    if (hit != HIT_HEAD || g_SawBlood || damage <= 0.0) return HAM_IGNORED

    // helmet: no blood from the game. Only for hits by an enemy (team hits don't bleed either).
    if (attacker < 1 || attacker > 32 || attacker == victim || !is_user_connected(attacker)) return HAM_IGNORED
    if (get_user_team(attacker) == get_user_team(victim)) return HAM_IGNORED

    new Float:pos[3]
    get_tr2(tr, TR_vecEndPos, pos)
    engfunc(EngFunc_MessageBegin, MSG_PVS, SVC_TEMPENTITY, pos, 0)
    write_byte(TE_BLOODSPRITE)
    engfunc(EngFunc_WriteCoord, pos[0])
    engfunc(EngFunc_WriteCoord, pos[1])
    engfunc(EngFunc_WriteCoord, pos[2])
    write_short(g_Spray)
    write_short(g_Drop)
    write_byte(BLOOD_RED)
    write_byte(head_size(victim))
    message_end()
    return HAM_IGNORED
}

// One big burst per headshot; the other shotgun pellets of the same shot stay small.
head_size(victim) {
    new Float:now = get_gametime()
    if (g_LastHead[victim] == now) return PELLET_SIZE
    g_LastHead[victim] = now
    return clamp(get_pcvar_num(g_pHead), 1, 60)
}

// TE_BLOODSPRITE: 1 type, 2-4 position, 5 spray, 6 drop, 7 color, 8 size
public msg_tempentity(msgid, dest, id) {
    if (!g_HitGroup) return PLUGIN_CONTINUE             // not during a hit: leave at once
    if (get_msg_arg_int(1) != TE_BLOODSPRITE) return PLUGIN_CONTINUE

    g_SawBlood = true
    new size = get_msg_arg_int(8)
    switch (g_HitGroup) {
        case HIT_HEAD: size = head_size(g_Victim)
        case HIT_LEFTLEG, HIT_RIGHTLEG: size = min(size, get_pcvar_num(g_pLegs))
        default: size = min(size, get_pcvar_num(g_pBody))
    }
    set_msg_arg_int(8, ARG_BYTE, clamp(size, 1, 60))
    return PLUGIN_CONTINUE
}
