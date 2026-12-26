-- PREGAME data: a share of a poison-tick buff's damage setup, rounded UP per damage type, for copies of the vanilla poison tick
-- f10ff30e (Static Poison's "static_tick", Vile Poison's "vile_tick", Scorched's "scorch_tick", Thermal Shock's "fuse_boom").
-- Rend's ceil (skills/maim.lua "rend_tick") on every damage slot of f10ff30e's setup. The slots overlay `Damage` ($#4, config
-- 2962365552) at 104-152 (dumper layout): $#5-$#11 Cut, Pierce, Blunt, Fire, Ice, Fog, Lightning and $#13 Poison are float32
-- (type 3902764048, as AttackMod); $#14-$#17 Wood, Stone, Metal, Explosion are integers (2556031774); $#12 Healing is left alone.
-- Once per buff: s_N = ceil(|$#N x $rate|) (the magnitude, as Rend's; the hit watcher's setups are negative), kept in our
-- own variables (the slots hold what the last tick wrote until the config refills them, OBSERVED: see M.code); every tick: $#N = s_N, dealt at AttackMod 1.0 (the caller replaces AttackMod with 1.0: **AttackMod does not scale the
-- integer slots**, OBSERVED: Explosion ticks at AttackMod 0.2 dealt the full amount, docs/mechanics/hits-and-reactions.md).
-- Ceil whatever the float-to-int store does: t = x stored as an integer, plus 1 if t < x.
-- The setup's amounts are saved at the first tick ($cb<N>) and every share is worked out from them.
-- Use: the caller's vars hold `rate` (float32, the share) and M.vars(); M.code() goes before the tick's damage (word 103 of
-- f10ff30e). Labels: "c_based", "c_have", "c_whole<N>", "c_pos<N>" (once per program).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the share is
-- worked out once per buff, each tick only copies.
local M = {}

local SLOTS = { { 5, "float32" }, { 6, "float32" }, { 7, "float32" }, { 8, "float32" }, { 9, "float32" }, { 10, "float32" },
    { 11, "float32" }, { 13, "float32" }, { 14, "sint32" }, { 15, "sint32" }, { 16, "sint32" }, { 17, "sint32" } }

function M.vars()
    local v = {
        { "cset", "bool" },
        -- the setup's own amounts, saved at the first tick (the share is always worked out from them)
        { "cbset", "bool" },
        { "cmag", "float32" },
        { "cint", "sint32" },
        { "czero", "float32" },
        { "cone", "float32", hex = "0000803f" },   -- as Rend's rone
        { "cltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },
        { "caddop", "impact_nodes.ValuesMathOperator", u8 = 0 },
        { "csubop", "impact_nodes.ValuesMathOperator", u8 = 1 },   -- the magnitude
        { "cmulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
    }
    for _, s in ipairs(SLOTS) do v[#v + 1] = { "c" .. s[1], s[2] } end
    for _, s in ipairs(SLOTS) do v[#v + 1] = { "cb" .. s[1], s[2] } end
    return v
end

function M.code()
    -- the slots hold what the last tick wrote (c_have below) until the config refills them, so a share worked
    -- out anew (Vile Poison -> Frozen Poison, elemental_poison.lua $ruse) would read the last tick, not the hit: 46 -> Vile 10 ->
    -- Frozen 2 instead of 8. Saved once per buff.
    local c = { { "gload", "$cbset" }, { "brt", "c_based" } }
    for _, s in ipairs(SLOTS) do c[#c + 1] = { "gload", "$#" .. s[1] }; c[#c + 1] = { "gstore", "$cb" .. s[1] } end
    c[#c + 1] = { "iconst1" }; c[#c + 1] = { "gstore", "$cbset" }
    c[#c + 1] = "c_based:"
    c[#c + 1] = { "gload", "$cset" }; c[#c + 1] = { "brt", "c_have" }
    for _, s in ipairs(SLOTS) do
        local n, whole = s[1], "c_whole" .. s[1]
        c[#c + 1] = { "ecall", "mul", "$cmag", "$cmulop", "$cb" .. n, "$rate" }; c[#c + 1] = { "pop" }
        -- the magnitude, as Rend's rend_pos (a hit watcher setup holds the hit's health change, negative: -9.2
        -- stored as -9 is not less than -9.2, so a signed ceil rounds toward zero: 46 -> 9, 68 -> 13 in a test)
        local pos = "c_pos" .. n
        c[#c + 1] = { "ecall", "equal", "$cltop", "$cmag", "$czero" }; c[#c + 1] = { "brf", pos }
        c[#c + 1] = { "ecall", "add", "$cmag", "$csubop", "$czero", "$cmag" }; c[#c + 1] = { "pop" }
        c[#c + 1] = pos .. ":"
        c[#c + 1] = { "ecall", "add", "$cint", "$caddop", "$cmag", "$czero" }; c[#c + 1] = { "pop" }
        c[#c + 1] = { "ecall", "equal", "$cltop", "$cint", "$cmag" }; c[#c + 1] = { "brf", whole }
        c[#c + 1] = { "ecall", "add", "$cint", "$caddop", "$cint", "$cone" }; c[#c + 1] = { "pop" }
        c[#c + 1] = whole .. ":"
        -- into the slot's own type (float32 for 5-13, the integer itself for 14-17)
        c[#c + 1] = { "ecall", "add", "$c" .. n, "$caddop", "$cint", "$czero" }; c[#c + 1] = { "pop" }
    end
    c[#c + 1] = { "iconst1" }; c[#c + 1] = { "gstore", "$cset" }
    c[#c + 1] = "c_have:"
    for _, s in ipairs(SLOTS) do c[#c + 1] = { "gload", "$c" .. s[1] }; c[#c + 1] = { "gstore", "$#" .. s[1] } end
    return c
end

return M
