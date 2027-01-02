# Changelog

## 1.0.1

- Keep the restock panel behind standard game windows such as the spellbook, including the vendor item picker.

## 1.0.0 - stable

- Per-visit item selection and selected purchase preview.
- Optional persistent gold reserve, verified before each purchase, with precise skip and partial-fill reasons.
- Native item icons and item tooltips in all tabs, stock status colors and local last-observed vendor hints.

## 0.3.0 - beta

- Shopping list, vendor offer picker, and account-wide profile-target clipboard for alts.
- Confirmed purchase session statistics, with exact inventory and money confirmation.
- Optional coordinated sell/repair/restock sequence. Automatic restocking remains opt-in.
- Lua 5.1 mock regressions; real game-client layout and secure execution not verified.

## 0.2.0 - beta

- Character-local Leveling, Raid and PvP restock profiles, preserving existing targets and disabling auto purchasing on switches.
- Configurable low-stock chat alerts independent of merchant state.
- Drag bag items into custom targets; additions still require explicit save.

- Docked panel now follows a moving or scaled merchant without reciprocal anchors; drag to detach or toggle Follow vendor to reconnect.
- Five instantly selectable and per-character saved themes: Dark teal, Classic gold, High contrast, Classic WoW (native dialog artwork and classic buttons) and Class colored (character class accents).

## 0.1.1 — beta

- Wait briefly for merchant geometry before displaying the panel, avoiding a temporary centered position with delayed merchant skins.

## 0.1.0 — beta (interface refinements)

- Opaque charcoal and teal merchant panel; compact height follows visible rows, with left/right screen-relative positioning.
- Clear preview of active targets, carried stock, deficit, purchase quantity, prices and visit spending; item status tooltips.
- Edit targets across pages, add custom items, set ammo and visit cap and enable auto mode, then save everything together. Unsaved edits are preserved through refreshes; explicit discard and close behavior.
- Auto remains opt-in, shared purchase safeguards unchanged; no merchant-frame anchor dependencies.

### Initial development

- Standalone Forever (interface 16001) merchant panel with paginated preview and editable per-character targets.
- Level-appropriate recognized vendor food/water, weapon-compatible ammo, optional class reagents and exact custom item targets.
- Gold-only purchase safeguards: live preview, whole-pack quantity checks, configurable shared visit spending cap, stock revalidation, serialized inventory confirmation, opt-in automatic purchases, no blind retries.
- Stop on combat, merchant close, stale preview or uncertain checkout; explicit acknowledgement required to retry an unconfirmed purchase.
- Original Lua implementation and Lua 5.1 mocked regression tests. Initial interface and a small vendor purchase were verified in Forever.
