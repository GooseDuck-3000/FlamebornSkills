-- "A hit without a weapon is no weapon hit": for every program that walks forEachHitEvent and tests the weapon category.
--
-- Why: forEachHitEvent leaves the weapon category variable UNTOUCHED when the hit has none (the game looks the category up
-- by its hash and writes only on success). A burn or poison tick, a companion's bite or a tool hit would then pass as the
-- weapon of the hit before it. So the loop clears the variable before each forEachHitEvent:
--   vars:  M.var("wcat") after the category variable (a patch of a vanilla program: M.var(<original variable number>))
--   code:  M.clear[1], M.clear[2] right after the loop's label
-- The clearing variable shares the category's first 4 bytes (`over`, build/impact_asm.lua); with those at 0 the rest is no
-- known category, and hasWeaponCategoryType answers 0.
-- Docs: docs/mechanics/hits-and-reactions.md#hits-without-a-weapon-category
local M = {}

function M.var(over) return { "wclear", "uint32", over = over } end

M.clear = { { "iconst0" }, { "gstore", "$wclear" } }

return M
