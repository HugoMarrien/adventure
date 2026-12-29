// What a new player starts with: these two items and nothing else. See addons/starting-items/README.md.
// The gifts of other mods are switched off in their own settings:
//   config/ars_nouveau-common.toml spawnBook, config/alexsmobs-common.toml giveBookOnStartup,
//   config/celestial_configs/celestial_artifacts-server.toml giveItemsOnStart
const STARTING_ITEMS = ['sophisticatedbackpacks:backpack', 'ars_nouveau:novice_spell_book']

PlayerEvents.loggedIn(event => {
  const player = event.player
  if (player.persistentData.getBoolean('pack_starting_items')) return
  player.persistentData.putBoolean('pack_starting_items', true)
  // Somebody who has already played here keeps what they have and gets nothing again
  if (player.stats.playTime > 0) return
  STARTING_ITEMS.forEach(id => player.give(id))
})