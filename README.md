COLE PROFESSION PLANNER
=======================

Cole Profession Planner is a price-aware profession leveling planner, built-in
Auction House scanner, craft profitability overlay, and Recipe Library for the
official World of Warcraft: Burning Crusade Classic Anniversary client 2.5.6.

FEATURES
--------

- Built-in Auction House scanner (Scan Full AH) with automatic live price
  updates whenever you manually browse, search, or click items at the AH.
- One-click craft reagent search (Search AH on recipe cards, Buy List at the
  Auction House, Shopping List search, and /cole buy) excluding vendor supplies.
- Live craft-page overlay with an Orange/Yellow/Green skill-up scale, skill-up
  probability %, Craft Cost, Auction Value, and Net Profit (after 5% AH cut).
- Standard Blizzard coin tooltips showing Auction price, Vendor Sell value,
  expected Disenchant value with reagent drop probabilities (% and qty range),
  and recipe Craft Cost / Auction Value / Craft Profit / DE Profit on scrolls.
- Exact vendor pricing for standard profession supplies (threads, dyes, vials,
  fluxes, spices, rods, woods) with automatic reputation & PvP discount support
  and discount tier variants (0% / -10% / -20%).
- Price-aware leveling routes (Economy & Fast modes) launched directly from
  your profession window (Plan Route) or the main Planner window, with bag/bank
  and alt inventory deductions, intermediate crafts, and item conversions.
- Docked Leveling Guide beside profession windows with a live progress bar,
  bag reagent counters, one-click Select recipe / How to learn, and Recalc Route.
- Recipe Library with search (by name, source, reagent, or alt), All / Known /
  Profitable filters, Skill / Profit / Cost sorting, and quick AH / + / Map buttons.
- Persistent Craft List with per-recipe quantities, estimated cost, LF Craft
  chat generator (/cole lf), and cross-character Alt Recipe Book (/cole who).
- Map and optional TomTom navigation for trainers, vendors, and mob drops.
- Automatic learned-profession skill and Anniversary phase detection.

INSTALLATION
------------

Place the ColeProfessionPlanner folder in:

World of Warcraft/_anniversary_/Interface/AddOns/

Open the planner with /cole, /cpp, or the minimap button.

COMMANDS
--------

- /cole or /cpp              Open or close the Planner window
- /cole lang <auto|en|ru>    Switch interface language live (Russian/English/Auto)
- /cole fullscan             Start or stop a full Auction House scan
- /cole scan [stop]          Scan prices for the selected leveling range
- /cole buy                  Search Craft List or selected recipe reagents at AH
- /cole list [search|clear]  Manage, search, or clear your Craft List
- /cole lf                   Generate a copyable LF Craft chat message
- /cole guide                Toggle the docked Leveling Guide
- /cole who <recipe>         Show which recorded characters know a recipe
- /cole tooltips             Toggle item and recipe tooltip prices
- /cole discount <auto|0..20> Auto-detect or pin your vendor discount
- /cole phase <1-6|auto>     Override or restore Anniversary content phase
- /cole price <id> <price>   Set a manual unit price (e.g. 12s50c)
- /cole clearprice <id>      Remove a manual unit price
- /cole pricecheck <id>      Inspect available price providers for an item
- /cole minimap              Restore a hidden minimap button
- /cole help                 List all commands in chat

OPTIONAL INTEGRATIONS
---------------------

Auctionator, TradeSkillMaster, TradeSkillMaster_AppHelper, Auctioneer, TomTom,
Baganator, Syndicator, Bagnon, and BagBrother are detected automatically. None
is required for the addon to load or scan Auction House prices.

PRIVACY
-------

The addon does not transmit personal or gameplay data outside World of
Warcraft. Settings, alt recipe caches, and price snapshots remain locally in
SavedVariables. Auction scans and searches only run inside the game when
initiated by the player at the Auction House.

This is an unofficial fan-made addon and is not affiliated with or endorsed by
Blizzard Entertainment.
