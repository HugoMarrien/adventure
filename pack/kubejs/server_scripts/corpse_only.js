// Corpse is the only mod that keeps a dead player's items: Twilight Forest's Charms of Keeping no longer drop.
// Their recipes, trades and effect are switched off by the corpse_only mod (addons/corpse-only).
LootJS.modifiers(event => {
  event.addTableModifier(/.*/).removeLoot(['twilightforest:charm_of_keeping_1', 'twilightforest:charm_of_keeping_2', 'twilightforest:charm_of_keeping_3'])
})