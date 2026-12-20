# jebbys_kol_meat_maximizer

A KoLmafia script for Kingdom of Loathing. It works out where your character is (level, path, in-run or aftercore, which zones you've unlocked, what you own), then sets you up for the most meat per adventure:

1. **Gear and familiar.** KoLmafia's maximizer equips your best +meat gear and picks the best meat familiar you own.
2. **Zone ranking.** Every zone you can adventure in right now gets a score: expected monster meat per adventure (base meat × your +meat%, weighted by how often each monster shows up and how often you get a fight), plus what the item drops sell for.
3. **Safety check.** Zones where you'd probably miss a lot or take a beating are skipped. The script lists them, so you can see what better stats would open up.
4. **Re-tune for the chosen zone.** If a zone's drops are worth a lot, the gear is re-balanced toward +item, weighted by how much +item is actually worth there compared to +meat.
5. **Buffs.** Meat buff skills are cast (they cost MP only). Meat potions can also be used, or bought, when they should earn back more than they cost (opt-in).
6. **Farming (optional).** It adventures in the best zone for as many turns as you ask, keeps your buffs up, and reports the meat you made.

## Install

Copy `scripts/meatimizer.ash` into the `scripts` folder of your KoLmafia install.

Or, once this repository is public on GitHub, run this in the KoLmafia gCLI:

```
git checkout https://github.com/Jebbys-Playthings/jebbys_kol_meat_maximizer.git
```

Needs KoLmafia r29000 or newer.

## Use

Type these in the gCLI:

| Command | What it does |
| --- | --- |
| `meatimizer` | Analyze, gear up, buff, and pick the best zone. Spends no adventures. |
| `meatimizer report` | Analyze only. Simulates the gear and changes nothing. |
| `meatimizer 50` | All of the above, then adventure 50 times in the best zone. |
| `meatimizer all` | Same, using every adventure you have left. |
| `meatimizer help` | List the settings. |

Fights use your normal KoLmafia combat setup (custom combat script or auto-attack) and your HP/MP recovery settings, the same as if you'd pressed Adventure yourself.

## Settings

Set these with `set jmm_NAME = VALUE` in the gCLI. To go back to the default, set it to nothing (`set jmm_NAME =`).

| Setting | Default | Meaning |
| --- | --- | --- |
| `jmm_buffs` | `skills` | `none`, `skills` (cast meat buff skills), or `profitable` (also use meat potions, buying them if needed, when they pay for themselves over the turns you're farming). Potions are only used when you farm with a number or `all`. |
| `jmm_maxBuffPrice` | `20000` | Most meat to pay for one potion. |
| `jmm_valueItems` | `true` | Count item drops at their sale value when ranking zones. |
| `jmm_refreshPrices` | `true` | Look up mall prices that are missing or older than 14 days for the top zones' drops. The first run can take a little while. |
| `jmm_mallValueFactor` | `0.9` | Share of the mall price you expect to get when you sell. Items that only sell at the mall minimum are counted at autosell. |
| `jmm_familiar` | `auto` | `auto`, `keep` (don't touch your familiar), or a familiar's name to always use. |
| `jmm_maximizerExtra` | *(empty)* | Extra maximizer text added to every maximize, e.g. `-offhand, +equip lucky gold ring`. |
| `jmm_location` | *(empty)* | Always farm this location instead of the best-scoring one. |
| `jmm_exclude` | *(empty)* | Comma-separated locations never to pick. |
| `jmm_allow` | *(empty)* | Comma-separated locations to consider even though they're on the built-in skip list. |
| `jmm_includeUnderwater` | `false` | Consider underwater (Sea) zones. |
| `jmm_minHitChance` | `70` | Minimum % chance to hit a zone's monsters before it counts as safe. |
| `jmm_maxHpLossPct` | `50` | Most % of your max HP an average fight may cost before a zone counts as unsafe. |
| `jmm_assumedRounds` | `4` | How many rounds a typical fight lasts, for that HP estimate. |
| `jmm_show` | `10` | How many zones to show in the ranking table. |

## How zones are scored

For each monster KoLmafia knows in a zone:

- **Meat:** the chance you meet it each adventure × its average base meat × (1 + your Meat Drop % / 100).
- **Drops:** the chance you meet it × each item's drop chance (boosted by Item Drop %, capped at 100%) × what that item sells for. Pickpocket-only, conditional and accordion-steal drops are left out, and fixed-rate drops aren't boosted.

Non-combat adventures count as zero, so zones with lots of non-combats score lower. Your current +combat/−combat modifiers are taken into account.

Mall prices are used when you can use the mall (aftercore, or out of Ronin). In Hardcore or Ronin, drops are valued at autosell.

## Skipped zones

To keep the farming loop simple and safe, the script never picks:

- clan dungeons (Hobopolis, Dreadsylvania, the Slime Tube), since they use up shared clan resources
- zones with daily limits or special rules, or that use up an item (the Daily Dungeon, Fernswarthy's Basement, the Tunnel of L.O.V.E., Gingerbread City, PirateRealm, FantasyRealm, the Shadow Rift, the Speakeasy, El Vibrato Island, psychoses jars, Grimstone and antique maps)
- boss lairs that close once the boss is beaten, and the Island War zones
- zones that need an outfit on (disguises, uniforms), since meat gear would replace it
- underwater zones, unless `jmm_includeUnderwater` is true
- holiday and event zones

Use `jmm_allow` to override any of these, or `jmm_location` to farm a specific zone.

## Limits

- The safety check is an estimate based on KoLmafia's hit and damage formulas. A strong combat script can farm tougher zones than it allows, and a weak one may struggle in zones it allows. Tune it with `jmm_minHitChance` and `jmm_maxHpLossPct`.
- Meat from non-combat adventures, from free fights, and from copying high-meat monsters isn't modeled.
- The meat total after farming counts only meat in hand. Item drops are extra until you sell them.
