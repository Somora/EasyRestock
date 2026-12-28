# EasyRestock

Lightweight, standalone vendor restocking for **World of Warcraft: Forever** (1.60.1, interface 16001). Version 1.0.0 is the first stable release. No dependency on another addon.

## Getting started

Install the single **EasyRestock** folder in `World of Warcraft/_forever_/Interface/AddOns/`, enable EasyRestock and open a merchant. A compact, opaque charcoal panel with teal accents appears beside the merchant; it chooses the other side if needed, anchors to the screen rather than to merchant skins and follows merchant movement while docked. Drag its title to detach; toggle **Follow vendor** in Targets to reattach. In Targets, click **Style** to cycle Dark teal, Classic gold, High contrast, Classic WoW (built-in dialog borders and classic red/gold buttons) and Class colored (dark surfaces with accents based on your character's class color). The selected style is applied and saved immediately per character, separately from the purchase targets.

- **Restock** displays your carried stock, targets, selected vendor offers and exact purchase cost. Tick or untick eligible item rows using their checkboxes; selection lasts for the current vendor visit and cancels any pending automatic attempt. **Buy selected (N)** purchases the complete selected paginated preview, within the visit limit and reserve. If the preview changes before you click, review it again.
- **Targets** lets you set food, water, ammunition and class reagent quantities. Set a target to 0 to disable it. Edit as many fields as needed, then select **Save targets** (or Enter) once. Unsaved edits stay across pages and refreshes; **Discard** resets them. The Auto and ammo controls, visit limit, gold reserve and custom additions are saved together.
- Food and water select the best eligible rank among recognized original-world vendor staples, based on the client's live required level and item level, then price. Older stock is never sold or discarded. Equal or higher ranks count toward the target; the addon refuses to downgrade if you already carry a stronger rank.
- Ammo chooses arrows for an equipped bow or crossbow, bullets for a gun. You can explicitly select arrows/bullets instead using the ammo button. The target is off by default for non-hunters.
- Appropriate class reagent options are shown for mages, priests, druids, paladins, shamans, rogues and warlocks. These are off by default; enable the supplies you actually use. Exact merchant availability and live usability are required.
- Add a custom item by entering its numeric ID or pasting an item link in **Targets**, then choose a quantity and save targets. Useful for pet food, profession supplies, consumables, poison ingredients, or vendor items that are not in the built-in catalog. A custom item that duplicates an active food/water/ammo target is not bought twice; disable that family target if you prefer the exact item.
- The per-character **Visit limit** defaults to **1 gold** (you can change it, or set 0 to prevent spending). It applies to all manual and automatic orders in a merchant visit, including reserved in-flight purchases. A separate **Gold reserve** (0 by default) leaves that amount in your purse for every EasyRestock manual and automatic purchase; it is checked again immediately before dispatch. It does not constrain other addons or purchases.
- **Auto: OFF** is the default. Turning this on authorizes one restock attempt on future merchant visits, still subject to the visit limit. Changing a setting does not cause a purchase immediately.
- **Stop** cancels remaining actions. A purchase already sent to the game cannot be undone. If the game never confirms a purchase, EasyRestock refuses to retry it. Check your bags; use `/er resetpending` to acknowledge the unresolved result before making another purchase.
- Open the settings outside the merchant with either `/er` or `/easyrestock`. Use `/er preview` to show the preview. Your settings are saved per character.

### Profiles, warnings and bag drops

- In Targets, click **Profile** to cycle Leveling, Raid and PvP. Your existing targets remain in Leveling; the new profiles start with editable suggested quantities and have independent food, water, ammo, reagent and custom targets. The visit spending cap, theme, gold reserve and low-stock threshold remain character-wide. Save or discard edits before switching. Switching disables Auto; opt in for a future merchant visit if desired.
- Set **Low stock %** from 0 (off) to 100. Save to enable. Below this percentage of an enabled target, a chat warning appears at login/bag updates, including outside a merchant, once per low-stock transition. Family counts include known usable ranks carried, rather than a specific merchant's tier; unknown counts are not reported as zero.
- Drag an item from a bag onto **Add item** (or the ID field). Its custom target appears in the list, but nothing is saved or purchased until you choose Save targets. Invalid cursor types are ignored; item-link and numeric input remain available.

## Purchase safety

- Previewed offers must be gold-priced, usable, purchasable, non-quest-starting items. Currency and other extended-cost offers, unknown or incomplete data, and unavailable stock are skipped. The modern Forever merchant fields are required for purchases.
- Required level, vendor index, item identity, price, pack size, available stock, money, target and remaining cap are checked immediately before buying. The addon rounds *down* to whole vendor packs, counts only carried inventory (not the bank), and never deliberately buys past the target.
- Each purchase command is bounded by the merchant's maximum stack and confirmed by inventory and personal-money changes before another command is sent. No blind retries. Merchant close, combat, a changed offer or unknown purchase result stops the queue.
- Closing the addon panel stops queued purchasing. EasyRestock never sells, destroys, equips, crafts or uses items. It does not repair and can work independently or coordinate with current EasySell/EasyAutoRepair versions without modifying their files or hooking vendor functions.
- Class reagent spell levels are conservative suggestions; the player chooses which actual supplies to track. Custom items offer an explicit fallback for any item not recognized in the food/water catalog or class preset.

### Validation

The offline suite mocks merchant APIs and UI events; it does not place any real purchases. The panel layout, a small vendor purchase and the opening-position fix were tested in Forever; broader real-client coverage, including multiple merchant pack types, is still useful. Start with **Auto OFF**, a small cap, a low-value item and an empty deficit. Verify preview price, inventory count, pack rounding and merchant-close behavior before enabling auto mode.

Run tests with Lua 5.1 via Python's `lupa.lua51`:

```sh
python -m unittest discover -s tests -v
```

Implementation API references are the Blizzard-generated client API declarations and native MerchantFrame on the [Forever branch of the WoW UI source](https://github.com/Gethe/wow-ui-source/tree/forever/Interface/AddOns), in particular [merchant item structure](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/MerchantFrameDocumentation.lua), [item information](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/ItemDocumentation.lua), and [merchant purchase behavior](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua). The addon is original source; competitor code is not used.

## Licensing

GNU General Public License v3.0; see [LICENSE](LICENSE). Project artwork is kept outside the runtime package.

CurseForge: [EasyRestock](https://www.curseforge.com/wow/addons/easyrestock). Releases are available on [GitHub](https://github.com/Somora/EasyRestock/releases). New builds may require CurseForge moderation before appearing in the client.

### Shopping list, vendor picker and account clipboard

- **Shopping** tab (or `/er shopping` away from merchants) lists deficits of
  enabled target categories, class reagents and custom items. Unknown counts
  are marked unknown rather than zero. This uses all usable ranks and is an
  advisory list; the actual vendor preview still enforces the best-rank and
  no-downgrade rules.
- In Targets, **Vendor list** opens a paginated list of eligible vendor offers.
  Choose an item by name; the current visit/index, identity, price and pack
  are rechecked. The custom target is staged, not bought or saved until
  **Save targets**.
- **Copy targets to alts** saves the active profile to an account clipboard.
  On an alt, choose the intended profile and click **Paste targets** twice
  to confirm replacement. Only target data and ammo preference copy; class
  reagents are validated against the destination class, character-specific
  theme, warning threshold, cap and gold reserve stay unchanged, and automatic spending
  is switched OFF.
- Shopping footer and `/er session` report confirmed purchase quantity and cost
  this login. Both carried item increase and matching personal-money decrease
  must confirm each command. Visit reserved amount remains conservative.

### Coordinated vendor visits (optional)

When current versions of the Easy vendor addons are installed together, use
`/evendor on` with the merchant closed to coordinate their automatic actions:
EasySell, then EasyAutoRepair, then EasyRestock. `/evendor off` restores each
addon's independent behavior. The command updates the settings of loaded
participants only; repeat after installing a previously absent addon or on
another character if needed. Coordination is off by default, does not enable
any individual addon's automatic mode, and requires no additional library.
It skips missing or disabled participants, stops on unconfirmed transactions,
uncertain external providers, combat or merchant close, and prints one summary
of confirmed proceeds and costs (including guild repair separately).
An older installed Easy vendor addon or an unknown/active ElvUI or Zygor vendor
provider prevents coordinated automatic actions; choose the appropriate
internal providers or disable coordination. Other unrelated addon/player
activity can still make attribution uncertain. Review any stopped transaction
in-game rather than retrying blindly. Lua mocks are not live UI/taint tests.

### Item icons, selection and vendor memory

All three tabs show original client item textures, current/target counts, and green/satisfied versus orange/deficit text (including labels, so color is not the only signal). Hover an item row to inspect the available item tooltip, precise reason for skipping or partially filling a target, and the last observed vendor if available. Family targets without known usable item data show representative category icons instead of claiming an exact item. Vendor memory uses only successful local observations of eligible vendor offers, stores at most 150 item records per character, and includes the vendor NPC name and zone/coordinates when the client supplies them safely. It is not a map tracker, database of all vendors, or promise of availability. The Shopping list includes observed vendor names; no data is sent anywhere.
