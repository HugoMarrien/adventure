// Iron and brass sheets need Create's Mechanical Press (user's choice, 2027-01-01).
// Thaumaturge has hand recipes for its own plates, and Almost Unified turns their result into Create's sheets.
// Thaumium and void metal plates keep their hand recipes.
ServerEvents.recipes(event => {
  event.remove({ id: 'thaumaturge:plate_iron' })
  event.remove({ id: 'thaumaturge:plate_brass' })
})
