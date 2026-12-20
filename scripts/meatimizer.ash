/*
 * Meatimizer (Jebby's Meat Maximizer)
 * ===================================
 * Works out where your character is in Kingdom of Loathing, then:
 *   1. puts on the gear and familiar that give the most meat (KoLmafia's maximizer),
 *   2. scores every zone you can adventure in right now by expected meat per
 *      adventure (monster meat x your +meat%, plus what the item drops sell for),
 *   3. skips zones where you'd probably lose fights, picks the best one, and maps the
 *      better zones you could farm with more stats or after unlocking them,
 *   4. casts meat buff skills and runs free daily meat boosts (like the Island Arena
 *      concert), and can use meat potions that pay for themselves,
 *   5. optionally farms for as many adventures as you ask, switching to a better zone
 *      as soon as one opens up or you get strong enough for it,
 *   6. after farming, autosells junk drops and logs meat per adventure by zone.
 * No-spend mode (on by default) makes sure nothing gets bought along the way.
 *
 * Usage (type in the gCLI):
 *   meatimizer          analyze, gear up, buff, pick the best zone (spends no adventures)
 *   meatimizer report   analyze only; changes nothing
 *   meatimizer 50       do all of the above, then farm for 50 adventures
 *   meatimizer all      ... farm with every adventure you have left
 *   meatimizer log      meat per adventure by zone from your past runs
 *   meatimizer help     list the settings
 *
 * Settings are ordinary KoLmafia properties, set with e.g. "set jmm_buffs = profitable".
 */
script "meatimizer.ash";
since r29000;

// ------------------------------------------------------------------
// Settings
// ------------------------------------------------------------------

string BUFF_MODE;           // none, free, profitable
boolean NO_SPEND;           // never buy anything
int MAX_BUFF_PRICE;         // most we'll pay for one meat potion
boolean VALUE_ITEMS;        // count the sale value of item drops
boolean REFRESH_PRICES;     // look up stale mall prices for the best zones' drops
float MALL_FACTOR;          // fraction of mall price we expect to actually get
string FAMILIAR_PREF;       // auto, keep, or a familiar name
string MAX_EXTRA;           // extra maximizer clauses
string FORCED_LOCATION;     // farm here instead of the best-scoring zone
boolean[string] USER_EXCLUDE;
boolean[string] USER_ALLOW;
boolean INCLUDE_UNDERWATER;
float MIN_HIT;              // minimum % chance to hit a zone's monsters
float MAX_HP_LOSS;          // most % of max HP a fight may cost
int ASSUMED_ROUNDS;         // rounds a typical fight lasts, for the HP estimate
int SHOW_ROWS;              // rows in the ranking table
boolean PIVOT;              // switch zones while farming
int RECHECK_EVERY;          // adventures between zone re-checks
float PIVOT_MARGIN;         // % better a zone must be before we switch to it
string SELL_JUNK;           // aftercore, always, never
boolean[string] KEEP_ITEMS; // never autosell these
boolean AUTO_CHOICES;       // answer choice adventures that have no option set while farming

boolean REPORT_ONLY = false;
float[item] VALUE_CACHE;
boolean[effect] TRACKED;    // buffs we applied and keep topped up while farming

string jmm_get(string name, string def) {
	string v = get_property("jmm_" + name);
	if (v == "") return def;
	return v;
}

boolean jmm_bool(string name, boolean def) {
	string v = jmm_get(name, "").to_lower_case();
	if (v == "") return def;
	return v == "true" || v == "yes" || v == "1";
}

int jmm_int(string name, int def) {
	string v = jmm_get(name, "");
	if (v == "" || !is_integer(v)) return def;
	return v.to_int();
}

float jmm_float(string name, float def) {
	string v = jmm_get(name, "");
	if (v == "") return def;
	return v.to_float();
}

string jmm_trim(string s) {
	int a = 0;
	int b = length(s);
	while (a < b && char_at(s, a) == " ") a += 1;
	while (b > a && char_at(s, b - 1) == " ") b -= 1;
	return substring(s, a, b);
}

boolean[string] csv_set(string s) {
	boolean[string] out;
	foreach i, part in split_string(s, ",") {
		string t = jmm_trim(part).to_lower_case();
		if (t != "") out[t] = true;
	}
	return out;
}

void load_settings() {
	BUFF_MODE = jmm_get("buffs", "free").to_lower_case();
	if (BUFF_MODE == "skills") BUFF_MODE = "free";
	if (!($strings[none, free, profitable] contains BUFF_MODE)) {
		print("jmm_buffs should be none, free or profitable (it is '" + BUFF_MODE + "'). Using free.", "orange");
		BUFF_MODE = "free";
	}
	NO_SPEND = jmm_bool("noSpend", true);
	MAX_BUFF_PRICE = jmm_int("maxBuffPrice", 20000);
	VALUE_ITEMS = jmm_bool("valueItems", true);
	REFRESH_PRICES = jmm_bool("refreshPrices", true);
	MALL_FACTOR = jmm_float("mallValueFactor", 0.9);
	FAMILIAR_PREF = jmm_trim(jmm_get("familiar", "auto"));
	MAX_EXTRA = jmm_trim(jmm_get("maximizerExtra", ""));
	FORCED_LOCATION = jmm_trim(jmm_get("location", ""));
	USER_EXCLUDE = csv_set(jmm_get("exclude", ""));
	USER_ALLOW = csv_set(jmm_get("allow", ""));
	INCLUDE_UNDERWATER = jmm_bool("includeUnderwater", false);
	MIN_HIT = jmm_float("minHitChance", 70.0);
	MAX_HP_LOSS = jmm_float("maxHpLossPct", 50.0);
	ASSUMED_ROUNDS = max(1, jmm_int("assumedRounds", 4));
	SHOW_ROWS = max(1, jmm_int("show", 10));
	PIVOT = jmm_bool("pivot", true);
	RECHECK_EVERY = max(1, jmm_int("recheckEvery", 25));
	PIVOT_MARGIN = jmm_float("pivotMargin", 10.0);
	SELL_JUNK = jmm_get("sellJunk", "aftercore").to_lower_case();
	if (!($strings[aftercore, always, never] contains SELL_JUNK)) {
		print("jmm_sellJunk should be aftercore, always or never (it is '" + SELL_JUNK + "'). Using aftercore.", "orange");
		SELL_JUNK = "aftercore";
	}
	KEEP_ITEMS = csv_set(jmm_get("keepItems", ""));
	AUTO_CHOICES = jmm_bool("autoChoices", true);
}

void show_help() {
	print_html("<b>Meatimizer</b>");
	print("Commands:");
	print("  meatimizer          analyze, gear up, buff, pick the best zone (spends no adventures)");
	print("  meatimizer report   analyze only; changes nothing");
	print("  meatimizer 50       gear up, buff, then farm for 50 adventures");
	print("  meatimizer all      ... farm with every adventure you have left");
	print("  meatimizer log      meat per adventure by zone from your past runs");
	print("");
	print("Settings (set with: set jmm_NAME = VALUE; clear with: set jmm_NAME =):");
	print("  jmm_noSpend          true | false: never buy anything, and pause KoLmafia's automatic buying");
	print("                       and your recovery script while meatimizer runs (default true)");
	print("  jmm_buffs            none | free | profitable   (default free)");
	print("                       free: cast meat buff skills and run free daily boosts (concert, fortune teller...).");
	print("                       profitable: also use meat potions when they earn back more than they're worth");
	print("                       (bought only when jmm_noSpend is false). Potions are only used when farming.");
	print("  jmm_maxBuffPrice     most meat to pay for one potion when buying is allowed (default 20000)");
	print("  jmm_pivot            true | false: switch to a better zone while farming (default true)");
	print("  jmm_recheckEvery     adventures between zone re-checks; level-ups always re-check (default 25)");
	print("  jmm_pivotMargin      % better a zone must be before switching to it (default 10)");
	print("  jmm_sellJunk         aftercore | always | never: autosell junk drops after farming (default aftercore)");
	print("  jmm_keepItems        comma-separated items never to autosell");
	print("  jmm_autoChoices      true | false: while farming, answer choice adventures you haven't set an option");
	print("                       for, picking meat, stats or skip (default true)");
	print("  jmm_valueItems       true | false: count item drops at sale value (default true)");
	print("  jmm_refreshPrices    true | false: look up stale mall prices for top zones (default true)");
	print("  jmm_mallValueFactor  share of mall price you expect to get when selling (default 0.9)");
	print("  jmm_familiar         auto | keep | a familiar's name (default auto)");
	print("  jmm_maximizerExtra   extra maximizer text, e.g. -offhand, +equip lucky gold ring");
	print("  jmm_location         always farm this location (no ranking, no switching)");
	print("  jmm_exclude          comma-separated locations never to pick");
	print("  jmm_allow            comma-separated locations to consider despite the built-in skip list");
	print("  jmm_includeUnderwater true | false (default false)");
	print("  jmm_minHitChance     % chance to hit a zone's monsters needed to farm it (default 70)");
	print("  jmm_maxHpLossPct     most % of max HP one fight may cost (default 50)");
	print("  jmm_assumedRounds    rounds a fight lasts, for that HP estimate (default 4)");
	print("  jmm_show             rows in the ranking table (default 10)");
}

// ------------------------------------------------------------------
// Small helpers
// ------------------------------------------------------------------

string fmt0(float f) {
	return to_string(f, "%,.0f");
}

string fmt1(float f) {
	return to_string(f, "%.1f");
}

// Locale-proof decimal for maximizer weights (always uses a period).
string weight_string(float w) {
	int k = round(w * 1000.0);
	int whole = k / 1000;
	string frac = to_string(k % 1000);
	while (length(frac) < 3) frac = "0" + frac;
	return to_string(whole) + "." + frac;
}

string first_word(string s) {
	int i = index_of(s, " ");
	if (i < 0) return s;
	return substring(s, 0, i);
}

// KoLmafia's hit formula: 50% at even stats, +/- 100/18 % per point.
float hit_pct(int attack, int defense) {
	float p = 100.0 * (attack - defense) / 18.0 + 50.0;
	if (p < 0.0) return 0.0;
	if (p > 100.0) return 100.0;
	return p;
}

stat attack_stat() {
	stat s = current_hit_stat();
	// Pastamancers and Saucerors mostly kill with spells, which scale with Mysticality.
	if (my_primestat() == $stat[mysticality] && my_buffedstat($stat[mysticality]) > my_buffedstat(s)) s = $stat[mysticality];
	return s;
}

int attack_stat_value() {
	return my_buffedstat(attack_stat());
}

// What an item is worth to you: mall price where you can sell in the mall,
// otherwise what the NPC autosell gives. Mall-minimum junk counts as autosell.
float item_value(item it) {
	if (it == $item[none]) return 0.0;
	if (VALUE_CACHE contains it) return VALUE_CACHE[it];
	int auto_price = max(0, autosell_price(it));
	float v = auto_price;
	if (can_interact() && is_tradeable(it)) {
		int hist = historical_price(it);
		int junk_line = max(100, 2 * auto_price);
		if (hist > junk_line) v = max(v, hist * MALL_FACTOR);
	}
	VALUE_CACHE[it] = v;
	return v;
}

// What it costs to buy one now; -1 if you can't simply buy it.
float buy_cost(item it) {
	if (can_interact() && is_tradeable(it)) {
		int p = mall_price(it);
		if (p > 0) return p;
	}
	int np = npc_price(it);
	if (np > 0) return np;
	return -1.0;
}

// ------------------------------------------------------------------
// Where you're at
// ------------------------------------------------------------------

boolean in_aftercore() {
	return get_property("kingLiberated").to_boolean();
}

void show_status() {
	string phase;
	if (in_aftercore()) phase = "Aftercore (the king is liberated)";
	else if (can_interact()) phase = "In a run, out of Ronin (casual or post-Ronin)";
	else if (in_hardcore()) phase = "In a Hardcore run";
	else phase = "In a Softcore run, still in Ronin";

	print_html("<b>Meatimizer</b>" + (REPORT_ONLY ? " (report only: nothing will change)" : ""));
	print("Where you're at: level " + my_level() + " " + my_class() + ", path: " + my_path() + ". " + phase + ".");
	print("Adventures " + my_adventures() + " | Meat " + fmt0(my_meat()) + " | HP " + my_hp() + "/" + my_maxhp()
		+ " | MP " + my_mp() + "/" + my_maxmp());
	print("Stomach " + my_fullness() + "/" + fullness_limit() + " | Liver " + my_inebriety() + "/" + inebriety_limit()
		+ " | Spleen " + my_spleen_use() + "/" + spleen_limit());
	print("Familiar: " + my_familiar() + " | Meat drop now: +" + fmt1(numeric_modifier("Meat Drop"))
		+ "% | Item drop now: +" + fmt1(numeric_modifier("Item Drop")) + "%");
	if (!VALUE_ITEMS) print("Item drops are not being counted (jmm_valueItems = false).");
	else if (can_interact()) print("You can use the mall, so item drops are valued at mall prices (junk at autosell).");
	else print("No mall access yet, so item drops are valued at autosell prices.");
	print("No-spend mode: " + (NO_SPEND ? "on, nothing will be bought" : "off") + " | Buffs: " + BUFF_MODE
		+ " | Zone switching while farming: " + ((PIVOT && FORCED_LOCATION == "") ? "on" : "off"));
}

// ------------------------------------------------------------------
// Which zones to consider
// ------------------------------------------------------------------

// Areas that cost a limited resource, belong to your clan, are quest/boss
// set pieces, or have rules that don't fit "keep fighting here for meat".
boolean[string] SKIP_PARENTS = $strings[Clan Basement, Removed, Psychoses, Grimstone, Batfellow Area, Item-Driven, Astral, Antique Maps, Memories, PastEvents, Holiday, Unsorted, Portal, IsleWar];
boolean[string] SKIP_ZONES = $strings[Fernswarthy's Tower, Tunnel of L.O.V.E., LT&T, Gingerbread City, PirateRealm, FantasyRealm, Deep Machine Tunnels, Speakeasy, Spelunky Area, Video Game Dungeon, Server Room, Shadow Rift, Sorceress];
// Limited-use zones and boss lairs (the boss shows up after a few turns and the zone closes).
boolean[location] SKIP_LOCATIONS = $locations[The Daily Dungeon, The Boss Bat's Lair, Throne Room, Summoning Chamber, Haert of the Cyrpt, The Nemesis' Lair, A Massive Ziggurat, The Typical Tavern Cellar, Mist-Shrouded Peak];

boolean location_allowed(location l) {
	string lname = l.to_string().to_lower_case();
	if (USER_ALLOW contains lname) return can_adventure(l);
	if (USER_EXCLUDE contains lname) return false;
	if (l.nocombats) return false;
	if (SKIP_LOCATIONS contains l) return false;
	if ((SKIP_PARENTS contains l.parent) || (SKIP_ZONES contains l.zone)) return false;
	// Zones that need an outfit on would lose it when we swap to meat gear.
	if (lname.contains_text("disguise") || lname.contains_text("uniform")) return false;
	if (!INCLUDE_UNDERWATER && l.environment == "underwater") return false;
	return can_adventure(l);
}

// ------------------------------------------------------------------
// Scoring a zone
// ------------------------------------------------------------------

record loc_eval {
	location loc;
	float combat_pct;   // % of turns that are fights
	float base_meat;    // meat per turn before +meat%
	float meat;         // meat per turn with your +meat%
	float items;        // sale value of drops per turn
	float marg_item;    // value per turn of one more +1% item drop
	float total;        // meat + items
	float meat_pct;     // +meat% this was scored with
	float item_pct;     // +item% this was scored with
	float weight;       // +item weight the gear was tuned with
	string problem;     // why it isn't safe to farm ("" if fine)
	int need_attack;    // attack stat needed to hit everything reliably
	int need_moxie;     // Moxie needed to keep fights within your HP budget
};

loc_eval evaluate(location l, float meat_pct, float item_pct) {
	loc_eval e;
	e.loc = l;
	e.meat_pct = meat_pct;
	e.item_pct = item_pct;
	float meat_mult = max(0.0, 1.0 + meat_pct / 100.0);
	float item_mult = max(0.0, 1.0 + item_pct / 100.0);
	int atk_stat = attack_stat_value();
	int moxie = my_buffedstat($stat[moxie]);
	float hp_budget = my_maxhp() * MAX_HP_LOSS / 100.0;
	float hit_margin = (MIN_HIT - 50.0) * 0.18;

	foreach m, r in appearance_rates(l, true) {
		// Some quest zones report NaN rates, and ASH sorts NaN above every number,
		// so insist on a real percentage.
		if (m == $monster[none] || !(r > 0.0 && r <= 100.0)) continue;
		float p = r / 100.0;
		e.combat_pct += r;
		e.base_meat += p * max(0, meat_drop(m));

		if (VALUE_ITEMS) {
			foreach i, d in item_drops_array(m) {
				if (!(d.rate > 0.0 && d.rate <= 100.0)) continue;
				// pickpocket-only, conditional and accordion-steal drops aren't normal drops
				if (d.type.contains_text("p") || d.type.contains_text("c") || d.type.contains_text("a")) continue;
				float v = item_value(d.drop);
				if (v <= 0) continue;
				float base_chance = d.rate / 100.0;
				if (d.type.contains_text("f")) {
					// fixed-rate drop: +item does nothing
					e.items += p * v * min(1.0, base_chance);
				} else {
					float chance = base_chance * item_mult;
					e.items += p * v * min(1.0, chance);
					if (chance < 1.0) e.marg_item += p * v * base_chance / 100.0;
				}
			}
		}

		if (m.boss) {
			if (e.problem == "") e.problem = "boss fight: " + m;
			continue;
		}
		int def = monster_defense(m);
		int atk = monster_attack(m);
		e.need_attack = max(e.need_attack, ceil(def + hit_margin));
		float dmg = expected_damage(m) * ASSUMED_ROUNDS;
		if (dmg > hp_budget && dmg > 0) {
			float evade_needed = 100.0 * (1.0 - hp_budget / dmg);
			e.need_moxie = max(e.need_moxie, ceil(atk + (evade_needed - 50.0) * 0.18));
		}
		if (e.problem != "") continue;
		float hit = hit_pct(atk_stat, def);
		float evade = hit_pct(moxie, atk);
		float loss = (1.0 - evade / 100.0) * dmg;
		if (hit < MIN_HIT) e.problem = "you'd hit " + m + " only about " + round(hit) + "% of the time";
		else if (loss > hp_budget) e.problem = m + " would cost you about " + round(loss) + " HP a fight";
	}

	e.meat = e.base_meat * meat_mult;
	e.total = e.meat + e.items;
	if (!(e.total >= 0.0 && e.total < 100000000.0)) e.total = 0.0;
	if (e.combat_pct <= 0 && e.problem == "") e.problem = "no known fights";
	return e;
}

// What you'd need to farm a zone safely, in words.
string needs_text(loc_eval e) {
	if (e.problem.starts_with("boss") || e.problem == "no known fights") return e.problem;
	string out = "";
	int atk_now = attack_stat_value();
	if (e.need_attack > atk_now) {
		out = "about " + e.need_attack + " " + attack_stat() + " (you have " + atk_now + ")";
	}
	int mox_now = my_buffedstat($stat[moxie]);
	if (e.need_moxie > mox_now) {
		if (out != "") out += " and ";
		out += "about " + e.need_moxie + " Moxie or more HP (you have " + mox_now + " Moxie, " + my_maxhp() + " max HP)";
	}
	if (out == "") return e.problem;
	return "needs " + out;
}

loc_eval[int] rank_locations(float meat_pct, float item_pct) {
	loc_eval[int] out;
	foreach l in $locations[] {
		if (!location_allowed(l)) continue;
		loc_eval e = evaluate(l, meat_pct, item_pct);
		if (e.total <= 0) continue;
		out[count(out)] = e;
	}
	sort out by -value.total;
	return out;
}

// Look up mall prices we have no recent record of, for the drops in the top zones.
boolean refresh_prices(loc_eval[int] ranked, int top) {
	boolean[int] ids;
	int n = 0;
	foreach i, e in ranked {
		if (n >= top) break;
		if (e.problem != "") continue;
		n += 1;
		foreach m, r in appearance_rates(e.loc, true) {
			if (m == $monster[none] || !(r > 0.0 && r <= 100.0)) continue;
			foreach j, d in item_drops_array(m) {
				if (!(d.rate > 0.0) || !is_tradeable(d.drop)) continue;
				if (historical_price(d.drop) <= 0 || historical_age(d.drop) > 14.0) ids[d.drop.to_int()] = true;
			}
		}
	}
	if (count(ids) == 0) return false;
	print("Looking up current mall prices for " + count(ids) + " item drop(s) in the top zones...");
	int updated = mall_prices(ids);
	clear(VALUE_CACHE);
	return true;
}

// How much +item% is worth relative to +meat% in this zone, as a maximizer weight.
float item_weight_for(loc_eval e) {
	if (!VALUE_ITEMS || e.marg_item <= 0) return 0.0;
	if (e.base_meat <= 0) return 5.0;
	return min(20.0, e.marg_item / (e.base_meat / 100.0));
}

// Meat-equivalent per adventure from one point of maximizer score.
float value_per_point(loc_eval e, float w) {
	if (e.base_meat > 0) return e.base_meat / 100.0;
	if (w > 0) return e.marg_item / w;
	return 0.0;
}

// ------------------------------------------------------------------
// Gear and familiar
// ------------------------------------------------------------------

record fam_score {
	familiar fam;
	float score;
};

record mod_pair {
	float meat;
	float item;
};

// Maximizer "switch" clauses for the familiars most likely to help.
string familiar_clause(float w) {
	string pref = FAMILIAR_PREF.to_lower_case();
	if (pref == "keep") return "";
	if (pref != "auto" && pref != "") {
		familiar f = to_familiar(FAMILIAR_PREF);
		if (f == $familiar[none] || !have_familiar(f)) {
			print("jmm_familiar is '" + FAMILIAR_PREF + "', which isn't a familiar you can use. Choosing automatically.", "orange");
		} else {
			if (!REPORT_ONLY && my_familiar() != f) {
				boolean switched = use_familiar(f);
			}
			return (REPORT_ONLY && my_familiar() != f) ? ", switch " + f : "";
		}
	}

	fam_score[int] list;
	foreach f in $familiars[] {
		if (f == $familiar[none] || !have_familiar(f)) continue;
		int wt = familiar_weight(f) + weight_adjustment();
		float s = numeric_modifier(f, "Meat Drop", wt, $item[none]) + w * numeric_modifier(f, "Item Drop", wt, $item[none]);
		if (s <= 0) continue;
		fam_score fs;
		fs.fam = f;
		fs.score = s;
		list[count(list)] = fs;
	}
	sort list by -value.score;
	string out = "";
	foreach i, fs in list {
		if (i >= 4) break;
		out += ", switch " + fs.fam;
	}
	return out;
}

string build_expr(float w, string fam) {
	string expr = "meat";
	if (w >= 0.01) expr += ", " + weight_string(w) + " item";
	expr += fam;
	if (MAX_EXTRA != "") expr += ", " + MAX_EXTRA;
	return expr;
}

// Equip for real, or just simulate in report mode. Returns the resulting +meat% and +item%.
// The maximizer only uses gear you already have when equipping, so this never buys anything.
mod_pair run_maximizer(string expr) {
	mod_pair out;
	if (REPORT_ONLY) {
		boolean ok = maximize(expr, true);
		out.meat = numeric_modifier("Generated:_spec", "Meat Drop");
		out.item = numeric_modifier("Generated:_spec", "Item Drop");
	} else {
		if (!maximize(expr, false)) print("The maximizer reported a problem; carrying on with what it equipped.", "orange");
		out.meat = numeric_modifier("Meat Drop");
		out.item = numeric_modifier("Item Drop");
	}
	return out;
}

// Gear up for one zone (balancing +meat and +item for its drops) and score it again.
loc_eval tune_for(loc_eval e) {
	set_location(e.loc);
	float w = item_weight_for(e);
	mod_pair tuned = run_maximizer(build_expr(w, familiar_clause(w)));
	loc_eval again = evaluate(e.loc, tuned.meat, tuned.item);
	again.weight = w;
	return again;
}

// The best zone that's still safe once you're geared for it. loc is none if there isn't one.
loc_eval pick_best(loc_eval[int] ranked) {
	loc_eval nothing;
	int tries = 0;
	foreach i, e in ranked {
		if (e.problem != "") continue;
		if (tries >= 5) break;
		tries += 1;
		loc_eval tuned = tune_for(e);
		if (tuned.problem != "") {
			print("With meat gear on, " + e.loc + " looks risky (" + tuned.problem + "). Trying the next zone.", "orange");
			continue;
		}
		return tuned;
	}
	return nothing;
}

// ------------------------------------------------------------------
// Choice adventures
// ------------------------------------------------------------------
// When a choice adventure comes up that has no option set (KoLmafia leaves most quest
// zones' choices on "manual control", including the Castle in the Clouds, the Hidden
// City and the Neverending Party), KoLmafia aborts, and that ends any running script.
// While farming, meatimizer points KoLmafia's choiceAdventureScript setting at
// jmm_choice_hook below, which answers those choices first. Choices you have set an
// option for are left to KoLmafia as usual.
//
// KoLmafia calls the hook without running this script's setup, so the hook and the
// functions it uses must not rely on global variables.

string CHOICE_HOOK = "jmm_choice_hook@meatimizer.ash";

// Choices whose spoilers don't say enough for the general rules below.
int jmm_known_choice(int choice) {
	if (choice == 675) return 3;   // Castle Top Floor (Goth): 3 thin black candles
	if (choice == 676) return 4;   // Castle Top Floor (Raver): go on to the Punk Rock Giant, who pays 500 meat
	if (choice == 677) return 3;   // Castle Top Floor (Steampunk): brass gear
	return 0;
}

// Pick an option that costs nothing: meat, then stats, then a heal, then a plain skip.
// Options that start a fight, spend or give something up, or need an item or outfit are never picked.
int jmm_pick_choice(string[int] options) {
	string[int] risky_words = split_string(" fight| lose| lost| pay| cost| spend| use | give| trade| sell| remove| boss| with | wearing| if you have| requires", "\\|");
	int best = 0;
	int best_rank = 0;
	foreach n, text in options {
		string t = " " + text.to_lower_case() + " ";
		foreach punct in $strings[(, ), \,, ;, :] t = replace_string(t, punct, " ");
		boolean risky = false;
		foreach i, w in risky_words {
			if (t.contains_text(w)) risky = true;
		}
		if (risky) continue;
		int rank = 0;
		if (t.contains_text(" meat")) rank = 4;
		else if (t.contains_text("stats") || t.contains_text("substats")) rank = 3;
		else if (t.contains_text(" restore") || t.contains_text(" heal")) rank = 2;
		else if (t.contains_text("skip adventure") && !t.contains_text("then skip") && !t.contains_text("otherwise skip")) rank = 1;
		if (rank > best_rank) {
			best = n;
			best_rank = rank;
		}
	}
	return best;
}

void jmm_choice_hook(int choice, string page) {
	// Only while meatimizer is farming. The turn limit keeps this from acting after a
	// run that was cut off, until the next run puts your setting back.
	if (get_property("jmm_guardActive") != "true") return;
	string hook_until = get_property("jmm_choiceHookUntil");
	if (!is_integer(hook_until) || my_turncount() > hook_until.to_int()) return;
	// Leave choices you've set an option for to KoLmafia.
	string pref = get_property("choiceAdventure" + choice);
	if (pref != "" && pref != "0") return;

	string[int] options = available_choice_options(true);
	int pick = jmm_known_choice(choice);
	if (pick == 0 || !(options contains pick)) pick = jmm_pick_choice(options);
	if (pick == 0) {
		set_property("jmm_unhandledChoice", choice);
		return;
	}
	print("Choice adventure #" + choice + " has no option set, so meatimizer picked: " + options[pick], "gray");
	buffer result = run_choice(pick);
}

// ------------------------------------------------------------------
// Settings meatimizer changes while it runs
// ------------------------------------------------------------------
// No-spend mode: KoLmafia's own HP/MP recovery buys restoratives only through the
// autoSatisfyWithNPCs and autoSatisfyWithMall settings, and a recovery script can buy
// on its own, so those are switched off. Farming: choiceAdventureScript points at the
// hook above. Everything is put back afterwards, and on the next run if KoLmafia was
// closed or the script was stopped before it could.

boolean[string] GUARDED_PREFS = $strings[autoSatisfyWithMall, autoSatisfyWithNPCs, recoveryScript, choiceAdventureScript];

void restore_prefs() {
	if (get_property("jmm_guardActive") != "true") return;
	foreach p in GUARDED_PREFS {
		string saved = get_property("jmm_saved_" + p);
		if (saved.starts_with("v:")) set_property(p, substring(saved, 2));
		set_property("jmm_saved_" + p, "");
	}
	set_property("jmm_choiceHookUntil", "");
	set_property("jmm_guardActive", "");
}

void guard_prefs(boolean no_spend, boolean answer_choices, int turns) {
	if (!no_spend && !answer_choices) return;
	if (get_property("jmm_guardActive") != "true") {
		foreach p in GUARDED_PREFS {
			string v = get_property(p);
			if (p == "choiceAdventureScript" && v == CHOICE_HOOK) v = "";
			set_property("jmm_saved_" + p, "v:" + v);
		}
		set_property("jmm_guardActive", "true");
	}
	if (no_spend) {
		set_property("autoSatisfyWithMall", "false");
		set_property("autoSatisfyWithNPCs", "false");
		string rs = get_property("recoveryScript");
		if (rs != "") {
			print("No-spend mode: pausing your recovery script (" + rs + ") while meatimizer runs, since it may buy restoratives. "
				+ "KoLmafia's built-in recovery will heal you with what you have.", "gray");
			set_property("recoveryScript", "");
		}
	}
	if (answer_choices) {
		string cs = get_property("choiceAdventureScript");
		if (cs != "" && cs != CHOICE_HOOK) {
			print("You have a choice adventure script (" + cs + "), so meatimizer leaves choice adventures to it.", "gray");
		} else {
			set_property("choiceAdventureScript", CHOICE_HOOK);
			set_property("jmm_choiceHookUntil", my_turncount() + turns + 10);
		}
	}
}

// ------------------------------------------------------------------
// Buffs and daily freebies
// ------------------------------------------------------------------

// Boost commands that cost nothing but a daily use.
boolean[string] FREE_VERBS = $strings[concert, fortune, terminal, jukebox, styx, boombox, pool, photobooth, campaway, beach, monorail, telescope, spacegate, witchess];

record buff_plan {
	string display;
	string kind;       // skill, free, item, other
	string command;
	float score;       // maximizer score gained
	float gain;        // extra meat-equivalent per adventure
	int duration;
	boolean owned;     // for items: already in inventory
	float cost;        // -1 if we can't (or won't) get it
	float profit;      // over the turns it would last (or the turns you're farming)
	skill sk;
	item it;
	effect eff;
};

buff_plan[int] plan_buffs(string expr, loc_eval e, int planned_turns) {
	buff_plan[int] out;
	float vpp = value_per_point(e, e.weight);
	// Only skills, usable items and "other" sources (never food, booze, spleen or wishes).
	// equipScope 0 = speculate, don't change anything.
	foreach i, rec in maximize(expr, MAX_BUFF_PRICE, 1, 0, "cast, usable, other") {
		// Skip boosts worth less than half a percent of +meat (e.g. +food drop blessings).
		if (rec.score < 0.5) continue;
		buff_plan b;
		b.display = rec.display;
		if (b.display.starts_with("...or ")) b.display = substring(b.display, 6);
		b.command = rec.command;
		b.score = rec.score;
		b.sk = rec.skill;
		b.it = rec.item;
		b.eff = rec.effect;
		b.gain = rec.score * vpp;
		string source = (rec.command != "") ? rec.command : b.display;
		if (rec.skill != $skill[none] && rec.command.starts_with("cast")) {
			b.kind = "skill";
			b.duration = turns_per_cast(rec.skill);
		} else if (rec.item != $item[none] && source.contains_text("use ")) {
			b.kind = "item";
			b.duration = numeric_modifier(rec.item, "Effect Duration").to_int();
			b.owned = item_amount(rec.item) > 0;
			if (b.owned) b.cost = item_value(rec.item);
			else b.cost = NO_SPEND ? -1.0 : buy_cost(rec.item);
		} else if (FREE_VERBS contains first_word(source)) {
			b.kind = "free";
		} else {
			b.kind = "other";
		}
		int useful = b.duration;
		if (planned_turns > 0) useful = min(useful, planned_turns);
		b.profit = b.gain * useful - max(0.0, b.cost);
		out[count(out)] = b;
	}
	sort out by -value.profit;
	return out;
}

int apply_buffs(buff_plan[int] plans, boolean farming) {
	int applied = 0;
	boolean[effect] done;
	foreach i, b in plans {
		if (b.command == "" || BUFF_MODE == "none") continue;
		if (b.eff != $effect[none] && (done contains b.eff)) continue;
		boolean ok = false;
		if (b.kind == "skill") {
			ok = use_skill(1, b.sk);
		} else if (b.kind == "free") {
			ok = cli_execute(b.command);
		} else if (b.kind == "item") {
			if (BUFF_MODE != "profitable" || !farming || b.profit <= 0) continue;
			if (item_amount(b.it) == 0) {
				if (NO_SPEND || b.cost < 0) continue;
				if (can_interact()) {
					int bought = buy(1, b.it, MAX_BUFF_PRICE);
				} else {
					boolean bought_npc = buy(1, b.it);
				}
				if (item_amount(b.it) == 0) continue;
			}
			ok = use(1, b.it);
		}
		if (ok) {
			applied += 1;
			if (b.eff != $effect[none]) {
				done[b.eff] = true;
				TRACKED[b.eff] = true;
			}
		}
	}
	return applied;
}

void show_buff_plans(buff_plan[int] plans, boolean farming) {
	if (count(plans) == 0) {
		print("No further meat boosts found right now.");
		return;
	}
	string html = "<table border=1 cellpadding=2><tr><th>Boost you could still add</th><th>+Meat%</th>"
		+ "<th>Turns</th><th>Cost</th><th>Est. profit</th></tr>";
	int shown = 0;
	foreach i, b in plans {
		if (shown >= 12) break;
		shown += 1;
		string cost = "-";
		if (b.kind == "skill") cost = "MP";
		else if (b.kind == "free") cost = "free";
		else if (b.kind == "item") cost = (b.cost < 0) ? "?" : fmt0(b.cost);
		string turns = (b.duration > 0) ? to_string(b.duration) : "?";
		string profit = (b.kind == "item" && b.cost >= 0) ? fmt0(b.profit) : "?";
		string label = b.display;
		if (b.command == "") label += " (not available now)";
		else if (b.kind == "item" && !b.owned && NO_SPEND) label += " (you'd have to buy it)";
		else if (b.kind == "other") label += " (not run automatically)";
		html += "<tr><td>" + label + "</td><td>" + fmt1(b.score) + "</td><td>" + turns + "</td><td>" + cost
			+ "</td><td>" + profit + "</td></tr>";
	}
	print_html(html + "</table>");
	if (BUFF_MODE != "profitable") print("Set jmm_buffs = profitable to have potions used automatically when they pay off.", "gray");
	else if (!farming) print("Profitable potions are only used when you farm (give a number of adventures, or 'all').", "gray");
}

// ------------------------------------------------------------------
// Ranking and the opportunity map
// ------------------------------------------------------------------

void show_ranking(loc_eval[int] ranked, float meat_pct, float item_pct) {
	print_html("<b>Best meat zones you can farm now</b> (with +" + fmt1(meat_pct) + "% meat, +" + fmt1(item_pct) + "% item)");
	string html = "<table border=1 cellpadding=2><tr><th>#</th><th>Location</th><th>Fights %</th>"
		+ "<th>Meat/adv</th><th>Drops/adv</th><th>Total/adv</th></tr>";
	int shown = 0;
	foreach i, e in ranked {
		if (e.problem != "") continue;
		shown += 1;
		if (shown > SHOW_ROWS) break;
		html += "<tr><td>" + shown + "</td><td>" + e.loc + "</td><td>" + fmt0(e.combat_pct) + "</td><td>"
			+ fmt0(e.meat) + "</td><td>" + fmt0(e.items) + "</td><td><b>" + fmt0(e.total) + "</b></td></tr>";
	}
	if (shown == 0) html += "<tr><td colspan=6>No zone you can reach looks safe to farm.</td></tr>";
	print_html(html + "</table>");
}

// Good meat zones that open through quests or items, and how to open them.
string[location] unlock_hints() {
	string[location] h;
	string hidden = "opens during the level 11 Hidden City quest";
	string castle = "opens as you climb the Giant's Castle in the level 10 quest";
	h[$location[Barf Mountain]] = "needs Dinseylandfill access (the airport charter, or a one-day ticket to Dinseylandfill)";
	h[$location[Sloppy Seconds Diner]] = "needs Spring Break Beach access (the airport charter, or a one-day ticket to Spring Break Beach)";
	h[$location[Kokomo Resort]] = "needs the Tropical Contact High effect";
	h[$location[The Hidden Office Building]] = hidden;
	h[$location[The Hidden Hospital]] = hidden;
	h[$location[The Hidden Apartment Building]] = hidden;
	h[$location[The Hidden Bowling Alley]] = hidden;
	h[$location[The Castle in the Clouds in the Sky (Basement)]] = castle;
	h[$location[The Castle in the Clouds in the Sky (Ground Floor)]] = castle;
	h[$location[The Castle in the Clouds in the Sky (Top Floor)]] = castle;
	h[$location[The Icy Peak]] = "opens after the Trapper's level 8 quest, and needs at least 1 level of cold resistance";
	h[$location[Belowdecks]] = "opens after you finish the pirate quest on the Mysterious Island";
	h[$location[The Neverending Party]] = "needs the Neverending Party (an Item of the Month)";
	h[$location[Cobb's Knob Treasury]] = "opens with Cobb's Knob in the level 5 quest";
	return h;
}

// Zones that would beat your current best: ones you can reach but aren't strong enough
// for yet (with the stats you'd need), and good ones you haven't unlocked.
void show_opportunities(loc_eval[int] ranked, float meat_pct, float item_pct, float best_total) {
	int listed = 0;
	foreach i, e in ranked {
		if (e.problem == "" || e.total <= best_total) continue;
		if (listed >= 6) break;
		if (listed == 0) print_html("<b>Better zones you can reach once you're stronger:</b>");
		listed += 1;
		print("  " + e.loc + ": about " + fmt0(e.total) + " per adventure; " + needs_text(e) + ".", "gray");
	}

	loc_eval[int] locked;
	string[location] hints = unlock_hints();
	foreach l in hints {
		if (can_adventure(l)) continue;
		loc_eval e = evaluate(l, meat_pct, item_pct);
		if (e.total > best_total) locked[count(locked)] = e;
	}
	sort locked by -value.total;
	foreach i, e in locked {
		if (i >= 8) break;
		if (i == 0) print_html("<b>Better zones you haven't unlocked yet:</b>");
		string line = "  " + e.loc + ": about " + fmt0(e.total) + " per adventure. It " + hints[e.loc] + ".";
		if (e.problem != "") line += " Once it's open, it " + needs_text(e) + ".";
		print(line, "gray");
	}

	if (PIVOT && FORCED_LOCATION == "" && (listed + count(locked)) > 0)
		print("While farming, meatimizer re-checks zones every " + RECHECK_EVERY + " adventures and on every level-up, "
			+ "and switches to a better one as soon as you can farm it.", "gray");
}

// ------------------------------------------------------------------
// Session log
// ------------------------------------------------------------------

record log_row {
	string when;
	string zone;
	int advs;
	int meat;
	float drops;
	float meat_pct;
};

record zone_sum {
	string zone;
	int runs;
	int advs;
	int meat;
	float drops;
};

log_row[int] SEGMENTS;      // one row per zone farmed this run
location SEG_LOC;
int SEG_START_MEAT;
int SEG_START_TURN;
int[item] SEG_START_INV;

string log_file() {
	return "meatimizer_log_" + my_name().to_lower_case() + ".txt";
}

float inventory_gain_value(int[item] before) {
	float v = 0.0;
	foreach it, n in get_inventory() {
		int had = (before contains it) ? before[it] : 0;
		if (n > had) v += (n - had) * item_value(it);
	}
	return v;
}

void segment_begin(location l) {
	SEG_LOC = l;
	SEG_START_MEAT = my_meat();
	SEG_START_TURN = my_turncount();
	SEG_START_INV = get_inventory();
}

void segment_end() {
	log_row r;
	r.when = now_to_string("yyyy-MM-dd HH:mm");
	r.zone = SEG_LOC.to_string();
	r.advs = my_turncount() - SEG_START_TURN;
	r.meat = my_meat() - SEG_START_MEAT;
	r.drops = inventory_gain_value(SEG_START_INV);
	r.meat_pct = numeric_modifier("Meat Drop");
	if (r.advs > 0) SEGMENTS[count(SEGMENTS)] = r;
}

void show_run_summary() {
	if (count(SEGMENTS) == 0) {
		print("No adventures were spent.");
		return;
	}
	string html = "<table border=1 cellpadding=2><tr><th>Zone</th><th>Adventures</th><th>Meat</th><th>Meat/adv</th>"
		+ "<th>Drops value</th><th>Total/adv</th></tr>";
	int ta = 0;
	int tm = 0;
	float td = 0.0;
	foreach i, s in SEGMENTS {
		html += "<tr><td>" + s.zone + "</td><td>" + s.advs + "</td><td>" + fmt0(s.meat) + "</td><td>"
			+ fmt0(to_float(s.meat) / s.advs) + "</td><td>" + fmt0(s.drops) + "</td><td><b>"
			+ fmt0((s.meat + s.drops) / s.advs) + "</b></td></tr>";
		ta += s.advs;
		tm += s.meat;
		td += s.drops;
	}
	if (count(SEGMENTS) > 1) {
		html += "<tr><td><b>All zones</b></td><td>" + ta + "</td><td>" + fmt0(tm) + "</td><td>" + fmt0(to_float(tm) / ta)
			+ "</td><td>" + fmt0(td) + "</td><td><b>" + fmt0((tm + td) / ta) + "</b></td></tr>";
	}
	print_html("<b>Farming done.</b>");
	print_html(html + "</table>");
	print("Meat is what you have in hand (after any healing costs). Drops value is what the items you picked up sell for.");
}

void save_log() {
	if (count(SEGMENTS) == 0) return;
	log_row[int] rows;
	boolean had_file = file_to_map(log_file(), rows);
	foreach i, s in SEGMENTS rows[count(rows)] = s;
	if (!map_to_file(rows, log_file())) print("Couldn't write the meatimizer log file.", "orange");
}

void show_log() {
	log_row[int] rows;
	if (!file_to_map(log_file(), rows) || count(rows) == 0) {
		print("No runs logged yet. Farm with 'meatimizer 50' (or any number) and the results are saved here.");
		return;
	}
	zone_sum[string] by_zone;
	foreach i, r in rows {
		if (!(by_zone contains r.zone)) {
			zone_sum fresh;
			fresh.zone = r.zone;
			by_zone[r.zone] = fresh;
		}
		by_zone[r.zone].runs += 1;
		by_zone[r.zone].advs += r.advs;
		by_zone[r.zone].meat += r.meat;
		by_zone[r.zone].drops += r.drops;
	}
	zone_sum[int] list;
	foreach z, s in by_zone {
		if (s.advs > 0) list[count(list)] = s;
	}
	sort list by -(value.meat + value.drops) / value.advs;

	print_html("<b>Meat per adventure by zone</b> (all logged runs)");
	string html = "<table border=1 cellpadding=2><tr><th>Zone</th><th>Runs</th><th>Adventures</th><th>Meat/adv</th>"
		+ "<th>Drops/adv</th><th>Total/adv</th></tr>";
	foreach i, s in list {
		html += "<tr><td>" + s.zone + "</td><td>" + s.runs + "</td><td>" + s.advs + "</td><td>"
			+ fmt0(to_float(s.meat) / s.advs) + "</td><td>" + fmt0(s.drops / s.advs) + "</td><td><b>"
			+ fmt0((s.meat + s.drops) / s.advs) + "</b></td></tr>";
	}
	print_html(html + "</table>");

	print_html("<b>Most recent runs</b>");
	html = "<table border=1 cellpadding=2><tr><th>When</th><th>Zone</th><th>Adventures</th><th>+Meat%</th>"
		+ "<th>Meat/adv</th><th>Total/adv</th></tr>";
	int first = max(0, count(rows) - 10);
	for i from count(rows) - 1 downto first {
		log_row r = rows[i];
		if (r.advs <= 0) continue;
		html += "<tr><td>" + r.when + "</td><td>" + r.zone + "</td><td>" + r.advs + "</td><td>" + fmt0(r.meat_pct)
			+ "</td><td>" + fmt0(to_float(r.meat) / r.advs) + "</td><td>" + fmt0((r.meat + r.drops) / r.advs) + "</td></tr>";
	}
	print_html(html + "</table>");
	print("The log is saved in KoLmafia's data folder as " + log_file() + ".", "gray");
}

// ------------------------------------------------------------------
// Selling junk drops
// ------------------------------------------------------------------

// Junk: something that only sells for its autosell price anyway.
boolean is_junk(item it) {
	int auto_price = autosell_price(it);
	if (auto_price <= 0) return false;
	if (KEEP_ITEMS contains it.to_string().to_lower_case()) return false;
	// Never sell gear that helps farming.
	if (numeric_modifier(it, "Meat Drop") > 0 || numeric_modifier(it, "Item Drop") > 0) return false;
	if (can_interact() && is_tradeable(it)) {
		int p = historical_price(it);
		if (p <= 0) p = mall_price(it);
		return p > 0 && p <= max(100, 2 * auto_price);
	}
	// No mall price to go on: only sell plain items, never anything you could eat, drink, use or wear.
	return item_type(it) == "";
}

void sell_junk(int[item] before) {
	if (SELL_JUNK == "never") return;
	if (SELL_JUNK == "aftercore" && !in_aftercore()) {
		print("Not autoselling drops mid-run (jmm_sellJunk = aftercore).", "gray");
		return;
	}
	int[item] sell;
	string keep = "";
	int kept = 0;
	foreach it, n in get_inventory() {
		int had = (before contains it) ? before[it] : 0;
		int gained = n - had;
		if (gained <= 0) continue;
		if (is_junk(it)) {
			sell[it] = gained;
		} else if (is_tradeable(it) && item_value(it) >= 500 && kept < 8) {
			kept += 1;
			keep += (keep == "" ? "" : ", ") + it + " x" + gained + " (~" + fmt0(item_value(it)) + " each)";
		}
	}
	if (count(sell) > 0) {
		int meat_before = my_meat();
		int pieces = 0;
		batch_open();
		foreach it, n in sell {
			boolean queued = autosell(n, it);
			pieces += n;
		}
		boolean sold = batch_close();
		print("Autosold " + pieces + " junk item(s) for " + fmt0(my_meat() - meat_before) + " meat.", "blue");
	} else {
		print("No junk drops to autosell.");
	}
	if (keep != "") print("Kept these to sell in the mall: " + keep + ".", "gray");
}

// ------------------------------------------------------------------
// Farming, with zone switching
// ------------------------------------------------------------------

boolean[location] REACHABLE_AT_START;
boolean[location] UNSAFE_AT_START;

void remember_start(loc_eval[int] ranked) {
	foreach i, e in ranked {
		REACHABLE_AT_START[e.loc] = true;
		if (e.problem != "") UNSAFE_AT_START[e.loc] = true;
	}
}

// Re-rank zones with your current gear and stats. Returns the zone to farm next:
// the current one, a better one (already geared for), or none if there's nowhere to go.
loc_eval consider_pivot(loc_eval cur) {
	float mp = numeric_modifier("Meat Drop");
	float ip = numeric_modifier("Item Drop");
	loc_eval now = evaluate(cur.loc, mp, ip);
	now.weight = cur.weight;
	boolean can_stay = can_adventure(cur.loc);
	boolean cur_ok = can_stay && now.problem == "";
	float bar = cur_ok ? now.total * (1.0 + PIVOT_MARGIN / 100.0) : 0.0;

	int tries = 0;
	foreach i, e in rank_locations(mp, ip) {
		if (e.problem != "" || e.loc == cur.loc) continue;
		if (e.total <= bar) break;
		if (tries >= 3) break;
		tries += 1;
		loc_eval tuned = tune_for(e);
		if (tuned.problem != "" || tuned.total <= bar) continue;
		string why = "it's worth more now";
		if (!(REACHABLE_AT_START contains e.loc)) why = "it just opened up";
		else if (UNSAFE_AT_START contains e.loc) why = "you're strong enough for it now";
		print_html("<b>Switching zones:</b> " + cur.loc + " to " + e.loc + ", because " + why + ". About "
			+ fmt0(tuned.total) + " per adventure, up from " + fmt0(now.total) + ".");
		return tuned;
	}

	if (!can_stay) {
		loc_eval nothing;
		return nothing;
	}
	if (tries > 0) return tune_for(now);   // we tried other gear; put yours back for this zone
	return now;
}

boolean can_farm_now() {
	if (my_adventures() <= 0) {
		print("You have no adventures left, so I'll only plan.", "orange");
		return false;
	}
	if (my_inebriety() > inebriety_limit()) {
		print("You're overdrunk, so you can't adventure. I'll only plan.", "orange");
		return false;
	}
	return true;
}

boolean needs_rebuff() {
	foreach e in TRACKED {
		if (have_effect(e) <= 0) return true;
	}
	return false;
}

int turns_until_rebuff(int cap) {
	int s = cap;
	foreach e in TRACKED {
		int t = have_effect(e);
		if (t > 0 && t < s) s = t;
	}
	return max(1, s);
}

void explain_cutoff() {
	string c = get_property("jmm_unhandledChoice");
	if (c != "") {
		print("The run stopped at choice adventure #" + c + ", which has no option set and no option meatimizer "
			+ "could safely pick. Finish it in the relay browser (or type 'choice' in the gCLI to see the options, "
			+ "then 'choice N'). To have it answered next time, pick an option for it in KoLmafia's Choice Advs "
			+ "settings or type 'set choiceAdventure" + c + " = N', or keep meatimizer out of this zone with jmm_exclude.", "red");
	} else {
		print("The run was cut off before it finished (see KoLmafia's message above).", "red");
	}
	print("Junk drops weren't sold, since the run didn't finish.", "gray");
}

void farm(loc_eval start, int turns) {
	int[item] run_start_inv = get_inventory();
	clear(SEGMENTS);
	loc_eval cur = start;
	int spent = 0;
	int stalls = 0;
	int last_check = 0;
	int last_level = my_level();
	boolean can_pivot = PIVOT && FORCED_LOCATION == "";
	boolean warned_risky = false;
	print("Farming for " + turns + " adventure(s), starting at " + cur.loc + "...", "blue");
	segment_begin(cur.loc);
	set_property("jmm_unhandledChoice", "");

	// If KoLmafia aborts mid-run (a choice it won't automate, or you press Stop), the
	// script ends at once, but the finally block still runs: the summary and log are kept.
	boolean finished = false;
	try {
		while (spent < turns) {
			if (my_adventures() <= 0) {
				print("Out of adventures.");
				break;
			}
			if (my_inebriety() > inebriety_limit()) {
				print("You're overdrunk; stopping.", "red");
				break;
			}
			if (have_effect($effect[Beaten Up]) > 0) {
				print("You got Beaten Up; stopping so you can recover. Try raising your stats or a safer zone.", "red");
				break;
			}
	
			boolean leveled = my_level() != last_level;
			if (can_pivot && (leveled || spent - last_check >= RECHECK_EVERY || !can_adventure(cur.loc))) {
				if (leveled) print("Level " + my_level() + "! Re-checking zones...", "blue");
				last_check = spent;
				last_level = my_level();
				loc_eval next = consider_pivot(cur);
				if (next.loc == $location[none]) {
					print("You can't adventure at " + cur.loc + " any more, and no other zone looks safe. Stopping.", "red");
					break;
				}
				if (next.loc != cur.loc) {
					segment_end();
					segment_begin(next.loc);
					if (BUFF_MODE != "none") apply_buffs(plan_buffs(build_expr(next.weight, ""), next, turns - spent), true);
				} else if (next.problem != "" && !warned_risky) {
					print("Heads up: " + cur.loc + " now looks risky (" + next.problem + "), and nothing better is safe. Carrying on.", "orange");
					warned_risky = true;
				}
				cur = next;
			} else if (!can_adventure(cur.loc)) {
				print("You can't adventure at " + cur.loc + " any more. Stopping.", "red");
				break;
			}
	
			if (BUFF_MODE != "none" && needs_rebuff()) {
				effect[int] expired;
				foreach e in TRACKED {
					if (have_effect(e) <= 0) expired[count(expired)] = e;
				}
				foreach i, e in expired remove TRACKED[e];
				apply_buffs(plan_buffs(build_expr(cur.weight, ""), cur, turns - spent), true);
			}
	
			int chunk = min(turns - spent, turns_until_rebuff(10));
			if (can_pivot) chunk = min(chunk, max(1, RECHECK_EVERY - (spent - last_check)));
			int before = my_turncount();
			int meat_before = my_meat();
			boolean ok = adventure(chunk, cur.loc);
			int used = my_turncount() - before;
			spent += used;
			if (NO_SPEND && my_meat() < meat_before) {
				print("No-spend mode: your meat went down by " + fmt0(meat_before - my_meat()) + " over the last "
					+ used + " adventure(s), so something was bought. Stopping. Check your HP/MP recovery settings.", "red");
				break;
			}
			if (!ok) {
				print("KoLmafia stopped adventuring (a choice it couldn't handle, a fight it couldn't finish, or a recovery problem). Check the session log.", "red");
				break;
			}
			if (used == 0) {
				stalls += 1;
				if (stalls >= 3) {
					print("No adventures are being used; stopping so we don't loop.", "red");
					break;
				}
			} else {
				stalls = 0;
			}
		}
		finished = true;
	} finally {
		segment_end();
		show_run_summary();
		save_log();
		if (!finished) explain_cutoff();
	}
	sell_junk(run_start_inv);
}

// ------------------------------------------------------------------
// Main
// ------------------------------------------------------------------

void run_meatimizer(string mode, int turns) {
	show_status();
	location start_location = my_location();

	if (mode == "run" && !can_farm_now()) {
		mode = "plan";
		turns = 0;
	}
	if (mode == "run" && !in_aftercore()) {
		print("You're mid-ascension: these adventures will go to meat instead of your run.", "orange");
	}

	// 1. Gear up for raw +meat so we know what the zones are worth to you.
	print("Step 1: finding your best +meat gear and familiar...", "blue");
	mod_pair mods = run_maximizer(build_expr(0.0, familiar_clause(0.0)));

	// 2. Score every zone you can reach.
	print("Step 2: scoring every zone you can adventure in...", "blue");
	loc_eval[int] ranked = rank_locations(mods.meat, mods.item);
	if (VALUE_ITEMS && REFRESH_PRICES && can_interact()) {
		if (refresh_prices(ranked, 8)) ranked = rank_locations(mods.meat, mods.item);
	}
	remember_start(ranked);
	show_ranking(ranked, mods.meat, mods.item);

	// 3. Pick a zone, then re-tune gear for it (some zones reward +item too).
	print("Step 3: tuning gear for the best zone...", "blue");
	loc_eval best;
	if (FORCED_LOCATION != "") {
		location fl = to_location(FORCED_LOCATION);
		if (fl == $location[none]) {
			print("jmm_location is '" + FORCED_LOCATION + "', which KoLmafia doesn't know as a location.", "red");
			return;
		}
		if (!can_adventure(fl)) {
			print("jmm_location is " + fl + ", but you can't adventure there right now.", "red");
			return;
		}
		best = tune_for(evaluate(fl, mods.meat, mods.item));
		if (best.problem != "") print("Careful at " + fl + ": " + best.problem + ".", "orange");
	} else {
		best = pick_best(ranked);
	}

	if (best.loc == $location[none]) {
		print("I couldn't find a zone you can farm safely with your current stats. Level up or boost your stats, "
			+ "or loosen jmm_minHitChance / jmm_maxHpLossPct if you have strong combat tools.", "red");
		show_opportunities(ranked, mods.meat, mods.item, 0.0);
		if (REPORT_ONLY) set_location(start_location);
		return;
	}

	show_opportunities(ranked, best.meat_pct, best.item_pct, best.total);

	// 4. Buffs and free daily boosts, before any adventuring.
	string expr = build_expr(best.weight, "");
	if (!REPORT_ONLY && BUFF_MODE != "none") {
		print("Step 4: adding meat buffs and free daily boosts (" + BUFF_MODE + ")...", "blue");
		int n = apply_buffs(plan_buffs(expr, best, turns), mode == "run");
		if (n > 0) {
			loc_eval rescored = evaluate(best.loc, numeric_modifier("Meat Drop"), numeric_modifier("Item Drop"));
			rescored.weight = best.weight;
			best = rescored;
		}
	}
	show_buff_plans(plan_buffs(expr, best, turns), mode == "run");

	// Summary.
	print_html("<b>Best spot: " + best.loc + "</b>, about <b>" + fmt0(best.total) + "</b> meat-equivalent per adventure ("
		+ fmt0(best.meat) + " meat + " + fmt0(best.items) + " in drops) with +" + fmt1(best.meat_pct) + "% meat"
		+ (best.weight >= 0.01 ? " and +" + fmt1(best.item_pct) + "% item" : "") + ".");

	if (REPORT_ONLY) {
		set_location(start_location);
		print("Report only: your gear, familiar and buffs weren't changed.");
		return;
	}
	if (mode == "plan") {
		print("You're geared up. Adventure at " + best.loc + " yourself, or run 'meatimizer 50' (any number, or 'all') to farm.");
		return;
	}
	farm(best, turns);
}

void main(string ... args) {
	string cmd = "";
	foreach i, a in args cmd = cmd + (cmd == "" ? "" : " ") + a;
	cmd = jmm_trim(cmd).to_lower_case();

	string mode = "plan";
	int turns = 0;
	if (cmd == "help" || cmd == "?") {
		load_settings();
		show_help();
		return;
	}
	if (cmd == "log") {
		load_settings();
		show_log();
		return;
	}
	if (cmd == "" || cmd == "plan") {
		mode = "plan";
	} else if ($strings[report, sim, check, dry] contains cmd) {
		mode = "report";
	} else if (cmd == "all") {
		mode = "run";
		turns = my_adventures();
	} else if (is_integer(cmd)) {
		turns = cmd.to_int();
		mode = (turns > 0) ? "run" : "plan";
	} else {
		print("I don't understand '" + cmd + "'.", "red");
		show_help();
		return;
	}

	REPORT_ONLY = (mode == "report");
	load_settings();

	// Put back settings from a previous run that was cut off before it could.
	if (get_property("jmm_guardActive") == "true") {
		restore_prefs();
		print("Put back your purchase, recovery and choice adventure settings from a meatimizer run that was cut off.", "orange");
	}

	guard_prefs(NO_SPEND && !REPORT_ONLY, AUTO_CHOICES && mode == "run", turns);
	try {
		run_meatimizer(mode, turns);
	} finally {
		restore_prefs();
	}
}
