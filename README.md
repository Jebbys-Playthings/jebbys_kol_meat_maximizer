# jebbys_kol_meat_maximizer

**Meatimizer** is a KoLmafia script for Kingdom of Loathing. It works out where your character is (level, path, in-run or aftercore, which zones you've unlocked, what you own), then sets you up for the most meat per adventure, without spending meat:

1. **Gear and familiar.** KoLmafia's maximizer equips your best +meat gear and picks the best meat familiar you own.
2. **Zone ranking.** Every zone you can adventure in right now gets a score: expected monster meat per adventure (base meat × your +meat%, weighted by how often each monster shows up and how often you get a fight), plus what the item drops sell for.
3. **Safety check.** Zones where you'd probably miss a lot or take a beating are skipped.
4. **Opportunity map.** It lists the better zones you can't farm yet, with what each one needs: the Muscle/Moxie/Mysticality or HP for zones you're not strong enough for, and the quest or item that opens the ones you haven't unlocked.
5. **Re-tune for the chosen zone.** If a zone's drops are worth a lot, the gear is re-balanced toward +item, weighted by how much +item is actually worth there compared to +meat.
6. **Buffs and daily freebies first.** Before any adventuring it casts your meat buff skills and runs free daily meat boosts such as the Island Arena concert, the clan fortune teller, Source Terminal enhances and the VIP jukebox. Meat potions can also be used when they're worth it (opt-in).
7. **Farming with zone switching (optional).** It adventures for as many turns as you ask and keeps your buffs up. Every 25 adventures, and on every level-up, it re-checks the zones. As soon as a better one opens up or you're strong enough for it, it re-gears and moves there.
8. **After the run.** It shows meat per adventure for each zone you farmed, autosells junk drops (aftercore only, by default), and adds the results to a log you can view with `meatimizer log`.

**No-spend mode** is on by default. The script buys nothing itself. While it runs, it also switches off KoLmafia's automatic buying (`autoSatisfyWithMall`, `autoSatisfyWithNPCs`) and pauses your recovery script, so healing only uses what you already have. Your settings are put back when it finishes. If KoLmafia closes mid-run, they're put back the next time meatimizer starts. If your meat still goes down during a stretch of adventures, it stops and tells you.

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
| `meatimizer 50` | All of the above, then farm for 50 adventures, switching zones when a better one becomes available. |
| `meatimizer all` | Same, using every adventure you have left. |
| `meatimizer log` | Meat per adventure by zone across your logged runs, plus your most recent runs. |
| `meatimizer help` | List the settings. |

Fights use your normal KoLmafia combat setup (custom combat script or auto-attack) and its built-in HP/MP recovery, the same as if you'd pressed Adventure yourself.

Farming stops when you get Beaten Up, run out of adventures, become overdrunk, KoLmafia can't continue (for example a choice adventure nobody could answer), your meat goes down in no-spend mode, or no safe zone is left. However a run ends, even if KoLmafia aborts it, you still get the per-zone summary and the run is saved to the log.

## Settings

Set these with `set jmm_NAME = VALUE` in the gCLI. To go back to the default, set it to nothing (`set jmm_NAME =`).

| Setting | Default | Meaning |
| --- | --- | --- |
| `jmm_noSpend` | `true` | Never buy anything, and pause KoLmafia's automatic buying and your recovery script while meatimizer runs. |
| `jmm_buffs` | `free` | `none`; `free` (cast meat buff skills and run free daily boosts); or `profitable` (also use meat potions when the extra meat beats what the potion is worth). With no-spend on, only potions you already own are used. Potions are only used when you farm with a number or `all`. |
| `jmm_maxBuffPrice` | `20000` | Most meat to pay for one potion, when no-spend is off. |
| `jmm_pivot` | `true` | Switch to a better zone while farming. |
| `jmm_recheckEvery` | `25` | Adventures between zone re-checks. Level-ups always trigger a re-check. |
| `jmm_pivotMargin` | `10` | How much better (%) a zone must be before switching to it. |
| `jmm_sellJunk` | `aftercore` | `aftercore`, `always` or `never`: autosell junk drops after farming. |
| `jmm_keepItems` | *(empty)* | Comma-separated items never to autosell. |
| `jmm_autoChoices` | `true` | While farming, answer choice adventures you haven't set an option for (see below). |
| `jmm_valueItems` | `true` | Count item drops at their sale value when ranking zones. |
| `jmm_refreshPrices` | `true` | Look up mall prices that are missing or older than 14 days for the top zones' drops. The first run can take a little while. |
| `jmm_mallValueFactor` | `0.9` | Share of the mall price you expect to get when you sell. Items that only sell at the mall minimum are counted at autosell. |
| `jmm_familiar` | `auto` | `auto`, `keep` (don't touch your familiar), or a familiar's name to always use. |
| `jmm_maximizerExtra` | *(empty)* | Extra maximizer text added to every maximize, e.g. `-offhand, +equip lucky gold ring`. |
| `jmm_location` | *(empty)* | Always farm this location: no ranking and no switching. |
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

## Switching zones while farming

While farming, meatimizer re-ranks every zone you can reach with your current gear and stats, every `jmm_recheckEvery` adventures and after each level-up. If a safe zone beats your current one by `jmm_pivotMargin`%, it re-gears for that zone, checks it's still safe with the new gear, and moves there. It also moves if your current zone stops being available.

Most new zones open through quests, which meatimizer doesn't do. While farming, new zones usually become farmable because your stats grow. Zones you open some other way during the run (for example with a day pass) are picked up at the next re-check.

## Choice adventures

KoLmafia leaves the choice adventures in many quest zones on "manual control" by default, including the Castle in the Clouds, the Hidden City and the Neverending Party. When one comes up, KoLmafia aborts, and that ends any script that's running.

While farming, meatimizer answers those choices itself. It temporarily points KoLmafia's `choiceAdventureScript` setting at a small handler inside meatimizer, and puts your setting back afterwards. The handler:

- only acts on choices you haven't set an option for. Anything you've set in KoLmafia's Choice Advs settings is used as usual.
- picks an option that costs nothing, using KoLmafia's descriptions of the options: meat first, then stats, then a heal, then skipping the adventure.
- never picks an option that starts a fight, spends or gives up something, or needs an item or outfit.
- on the Castle's Top Floor, takes the free item (thin black candles, brass gear) or heads to the Punk Rock Giant, who pays 500 meat.
- leaves alone any choice adventure script of your own. If you have one, meatimizer doesn't replace it.

If no option is safe (for example the Neverending Party's opening choice, which asks whether to take on a party quest), the run stops. The message names the choice and how to set an option for it. Finish that adventure in the relay browser, or type `choice` in the gCLI to see the options and `choice N` to pick one. To have it answered next time, set an option in KoLmafia's Choice Advs settings or type `set choiceAdventureNNN = N`. Set `jmm_autoChoices = false` to turn the handler off.

## Daily freebies

The free daily boosts it runs are ones KoLmafia's maximizer suggests for +meat (or +item, where drops matter). They're used only if you have the means (the item, the clan VIP access, the completed quest) and a use left today: the Island Arena concert, the clan fortune teller, Source Terminal enhances, the VIP jukebox, pool table and photo booth, the SongBoom boombox, the Beach Comb, and similar. Boosts that cost something (Asdon Martin fuel, demon summoning, Cargo Cultist Shorts pockets, wishes, food, booze or spleen) are only listed, never used.

## Selling junk

After farming (by default only in aftercore), items you picked up during the run are autosold if they'd only fetch their autosell price anyway. That means they're untradeable, or they sell at the mall minimum. Items worth more in the mall are kept and listed. Anything you could eat, drink, use or wear is kept unless it sells at the mall minimum. Gear that adds meat or item drop, and anything in `jmm_keepItems`, is always kept. Only items picked up during the run are sold, never anything you already had.

## The log

Each farming run adds one row per zone farmed to `meatimizer_log_<your name>.txt` in KoLmafia's `data` folder: when, the zone, adventures, meat, drop value and your +meat%. `meatimizer log` totals these by zone, so you can see which zones actually pay best for you.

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
- The stat targets in the opportunity map are estimates from the same formulas.
- The choice adventure handler reads KoLmafia's option descriptions. A choice KoLmafia has no description for is never answered automatically, and stops the run.
- Meat from non-combat adventures, from free fights, and from copying high-meat monsters isn't modeled.
- Meat totals count meat in hand. Drop values are estimates until you sell.
