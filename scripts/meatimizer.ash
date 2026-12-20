/*
 * Jebby's Meat Maximizer
 * ======================
 * Works out where your character is in Kingdom of Loathing, then:
 *   1. puts on the gear and familiar that give the most meat (KoLmafia's maximizer),
 *   2. scores every zone you can adventure in right now by expected meat per
 *      adventure (monster meat x your +meat%, plus what the item drops sell for),
 *   3. skips zones where you'd probably lose fights, and picks the best one,
 *   4. casts meat buff skills, and can use meat potions that pay for themselves,
 *   5. optionally farms that zone for as many adventures as you ask.
 *
 * Usage (type in the gCLI):
 *   meatimizer          analyze, gear up, buff, pick the best zone (spends no turns)
 *   meatimizer report   analyze only; changes nothing
 *   meatimizer 50       do all of the above, then adventure 50 times there
 *   meatimizer all      ... use every adventure you have left
 *   meatimizer help     list the settings
 *
 * Settings are ordinary KoLmafia properties, set with e.g. "set jmm_buffs = profitable".
 * Run "meatimizer help" to see them all.
 */
script "meatimizer.ash";
since r29000;

// ------------------------------------------------------------------
// Settings
// ------------------------------------------------------------------

string BUFF_MODE;           // none, skills, profitable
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
	BUFF_MODE = jmm_get("buffs", "skills").to_lower_case();
	if (!($strings[none, skills, profitable] contains BUFF_MODE)) {
		print("jmm_buffs should be none, skills or profitable (it is '" + BUFF_MODE + "'). Using skills.", "orange");
		BUFF_MODE = "skills";
	}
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
}

void show_help() {
	print_html("<b>Jebby's Meat Maximizer</b>");
	print("Commands:");
	print("  meatimizer          analyze, gear up, buff, pick the best zone (spends no turns)");
	print("  meatimizer report   analyze only; changes nothing");
	print("  meatimizer 50       gear up, buff, then adventure 50 times in the best zone");
	print("  meatimizer all      ... use every adventure you have left");
	print("");
	print("Settings (set with: set jmm_NAME = VALUE):");
	print("  jmm_buffs            none | skills | profitable   (default skills)");
	print("                       skills casts meat buff skills (MP only). profitable also uses meat potions,");
	print("                       buying them if needed, when they should earn back more than they cost.");
	print("                       Potions are only used when you farm (a number or 'all').");
	print("  jmm_maxBuffPrice     most meat to pay for one potion (default 20000)");
	print("  jmm_valueItems       true | false: count item drops at sale value (default true)");
	print("  jmm_refreshPrices    true | false: look up stale mall prices for top zones (default true)");
	print("  jmm_mallValueFactor  share of mall price you expect to get when selling (default 0.9)");
	print("  jmm_familiar         auto | keep | a familiar's name (default auto)");
	print("  jmm_maximizerExtra   extra maximizer text, e.g. -offhand, +equip lucky gold ring");
	print("  jmm_location         always farm this location (skip the ranking)");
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

// KoLmafia's hit formula: 50% at even stats, +/- 100/18 % per point.
float hit_pct(int attack, int defense) {
	float p = 100.0 * (attack - defense) / 18.0 + 50.0;
	if (p < 0.0) return 0.0;
	if (p > 100.0) return 100.0;
	return p;
}

int attack_stat_value() {
	int v = my_buffedstat(current_hit_stat());
	// Pastamancers and Saucerors mostly kill with spells, which scale with Mysticality.
	if (my_primestat() == $stat[mysticality]) v = max(v, my_buffedstat($stat[mysticality]));
	return v;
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

	print_html("<b>Jebby's Meat Maximizer</b>" + (REPORT_ONLY ? " (report only: nothing will change)" : ""));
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
	string problem;     // why it isn't safe to farm ("" if fine)
};

loc_eval evaluate(location l, float meat_pct, float item_pct) {
	loc_eval e;
	e.loc = l;
	float meat_mult = max(0.0, 1.0 + meat_pct / 100.0);
	float item_mult = max(0.0, 1.0 + item_pct / 100.0);
	int atk_stat = attack_stat_value();
	int moxie = my_buffedstat($stat[moxie]);
	float hp_budget = my_maxhp() * MAX_HP_LOSS / 100.0;

	foreach m, r in appearance_rates(l, true) {
		if (m == $monster[none] || r <= 0) continue;
		float p = r / 100.0;
		e.combat_pct += r;
		e.base_meat += p * max(0, meat_drop(m));

		if (VALUE_ITEMS) {
			foreach i, d in item_drops_array(m) {
				if (d.rate <= 0) continue;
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

		if (e.problem != "") continue;
		if (m.boss) {
			e.problem = "boss fight: " + m;
			continue;
		}
		float hit = hit_pct(atk_stat, monster_defense(m));
		float evade = hit_pct(moxie, monster_attack(m));
		float loss = (1.0 - evade / 100.0) * expected_damage(m) * ASSUMED_ROUNDS;
		if (hit < MIN_HIT) e.problem = "hard to hit " + m + " (about " + round(hit) + "% to hit)";
		else if (loss > hp_budget) e.problem = m + " hits hard (about " + round(loss) + " HP a fight)";
	}

	e.meat = e.base_meat * meat_mult;
	e.total = e.meat + e.items;
	if (e.combat_pct <= 0 && e.problem == "") e.problem = "no known fights";
	return e;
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
			if (m == $monster[none] || r <= 0) continue;
			foreach j, d in item_drops_array(m) {
				if (d.rate <= 0 || !is_tradeable(d.drop)) continue;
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

// ------------------------------------------------------------------
// Buffs
// ------------------------------------------------------------------

record buff_plan {
	string display;
	string kind;       // skill, item, other
	string command;
	float score;       // maximizer score gained
	float gain;        // extra meat-equivalent per adventure
	int duration;
	float cost;        // -1 if we can't price or buy it
	float profit;      // over the turns it would last (or the turns you're farming)
	skill sk;
	item it;
	effect eff;
};

buff_plan[int] plan_buffs(string expr, loc_eval e, float w, int planned_turns) {
	buff_plan[int] out;
	float vpp = value_per_point(e, w);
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
		if (rec.skill != $skill[none] && rec.command.starts_with("cast")) {
			b.kind = "skill";
			b.duration = turns_per_cast(rec.skill);
		} else if (rec.item != $item[none] && rec.command.contains_text("use ")) {
			b.kind = "item";
			b.duration = numeric_modifier(rec.item, "Effect Duration").to_int();
			b.cost = (item_amount(rec.item) > 0) ? item_value(rec.item) : buy_cost(rec.item);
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

int apply_buffs(buff_plan[int] plans, boolean allow_spend) {
	int applied = 0;
	boolean[effect] done;
	foreach i, b in plans {
		if (b.command == "") continue;
		if (b.eff != $effect[none] && (done contains b.eff)) continue;
		if (b.kind == "skill") {
			if (BUFF_MODE == "none") continue;
			if (use_skill(1, b.sk)) {
				applied += 1;
				done[b.eff] = true;
				TRACKED[b.eff] = true;
			}
		} else if (b.kind == "item") {
			if (BUFF_MODE != "profitable" || !allow_spend || b.profit <= 0) continue;
			if (item_amount(b.it) == 0) {
				if (b.cost < 0) continue;
				if (can_interact()) {
					int bought = buy(1, b.it, MAX_BUFF_PRICE);
				} else {
					boolean bought_npc = buy(1, b.it);
				}
				if (item_amount(b.it) == 0) continue;
			}
			if (use(1, b.it)) {
				applied += 1;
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
		else if (b.kind == "item") cost = (b.cost < 0) ? "?" : fmt0(b.cost);
		string turns = (b.duration > 0) ? to_string(b.duration) : "?";
		string profit = (b.kind == "other" || b.cost < 0) ? "?" : fmt0(b.profit);
		string label = b.display + (b.command == "" ? " (not available now)" : "");
		html += "<tr><td>" + label + "</td><td>" + fmt1(b.score) + "</td><td>" + turns + "</td><td>" + cost
			+ "</td><td>" + profit + "</td></tr>";
	}
	print_html(html + "</table>");
	if (BUFF_MODE != "profitable") print("Set jmm_buffs = profitable to have potions used automatically when they pay off.", "gray");
	else if (!farming) print("Profitable potions are only used when you farm (give a number of adventures, or 'all').", "gray");
}

// ------------------------------------------------------------------
// Reporting
// ------------------------------------------------------------------

void show_ranking(loc_eval[int] ranked, float meat_pct, float item_pct) {
	print_html("<b>Best meat zones you can reach now</b> (with +" + fmt1(meat_pct) + "% meat, +" + fmt1(item_pct) + "% item)");
	string html = "<table border=1 cellpadding=2><tr><th>#</th><th>Location</th><th>Fights %</th>"
		+ "<th>Meat/adv</th><th>Drops/adv</th><th>Total/adv</th></tr>";
	int shown = 0;
	float best_safe = 0.0;
	foreach i, e in ranked {
		if (e.problem != "") continue;
		if (shown == 0) best_safe = e.total;
		shown += 1;
		if (shown > SHOW_ROWS) break;
		html += "<tr><td>" + shown + "</td><td>" + e.loc + "</td><td>" + fmt0(e.combat_pct) + "</td><td>"
			+ fmt0(e.meat) + "</td><td>" + fmt0(e.items) + "</td><td><b>" + fmt0(e.total) + "</b></td></tr>";
	}
	if (shown == 0) html += "<tr><td colspan=6>No zone you can reach looks safe to farm.</td></tr>";
	print_html(html + "</table>");

	int listed = 0;
	foreach i, e in ranked {
		if (e.problem == "") continue;
		if (shown > 0 && e.total <= best_safe) break;
		if (listed >= 5) break;
		if (listed == 0) print("Better zones you can reach but probably can't farm safely yet:");
		listed += 1;
		print("  " + e.loc + ": about " + fmt0(e.total) + " per adventure, but " + e.problem, "gray");
	}
}

void show_unlock_hints(float meat_pct, float item_pct, float best_total) {
	string[location] hints;
	hints[$location[Barf Mountain]] = "needs Dinseylandfill access (the airport charter, or a one-day ticket to Dinseylandfill)";
	hints[$location[The Castle in the Clouds in the Sky (Top Floor)]] = "opens as you climb the Giant's Castle in the level 10 quest";
	hints[$location[Cobb's Knob Treasury]] = "opens with Cobb's Knob in the level 5 quest";
	foreach l, how in hints {
		if (can_adventure(l)) continue;
		loc_eval e = evaluate(l, meat_pct, item_pct);
		if (e.total <= best_total) continue;
		string tip = "Tip: " + l + " would give about " + fmt0(e.total) + " per adventure with this gear. It " + how + ".";
		if (e.problem != "") tip += " You'd also need stronger stats there (" + e.problem + ").";
		print(tip, "blue");
	}
}

// ------------------------------------------------------------------
// Farming
// ------------------------------------------------------------------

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

void farm(loc_eval best, int turns, string expr, float w) {
	int start_meat = my_meat();
	int start_turns = my_turncount();
	int spent = 0;
	int stalls = 0;
	print("Farming " + best.loc + " for " + turns + " adventure(s)...", "blue");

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
		if (BUFF_MODE != "none" && needs_rebuff()) {
			effect[int] expired;
			foreach e in TRACKED {
				if (have_effect(e) <= 0) expired[count(expired)] = e;
			}
			foreach i, e in expired remove TRACKED[e];
			apply_buffs(plan_buffs(expr, best, w, turns - spent), true);
		}

		int chunk = min(turns - spent, turns_until_rebuff(10));
		int before = my_turncount();
		boolean ok = adventure(chunk, best.loc);
		int used = my_turncount() - before;
		spent += used;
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

	int gained = my_meat() - start_meat;
	int used_total = my_turncount() - start_turns;
	print_html("<b>Farming done.</b> " + used_total + " adventure(s) at " + best.loc + ", meat change "
		+ fmt0(gained) + (used_total > 0 ? " (" + fmt0(to_float(gained) / used_total) + " per adventure)" : "") + ".");
	print("That's meat in hand only. Item drops are extra: sell them in the mall, or autosell them.");
}

// ------------------------------------------------------------------
// Main
// ------------------------------------------------------------------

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
	show_ranking(ranked, mods.meat, mods.item);

	// 3. Pick a zone, then re-tune gear for it (some zones reward +item too).
	print("Step 3: tuning gear for the best zone...", "blue");
	loc_eval best;
	boolean found = false;
	float best_w = 0.0;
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
		set_location(fl);
		best_w = item_weight_for(evaluate(fl, mods.meat, mods.item));
		mods = run_maximizer(build_expr(best_w, familiar_clause(best_w)));
		best = evaluate(fl, mods.meat, mods.item);
		found = true;
		if (best.problem != "") print("Careful at " + fl + ": " + best.problem + ".", "orange");
	} else {
		int tries = 0;
		foreach i, e in ranked {
			if (e.problem != "") continue;
			if (tries >= 5) break;
			tries += 1;
			set_location(e.loc);
			float w = item_weight_for(e);
			mod_pair tuned = run_maximizer(build_expr(w, familiar_clause(w)));
			loc_eval again = evaluate(e.loc, tuned.meat, tuned.item);
			if (again.problem != "") {
				print("With meat gear on, " + e.loc + " looks risky (" + again.problem + "). Trying the next zone.", "orange");
				continue;
			}
			best = again;
			best_w = w;
			mods = tuned;
			found = true;
			break;
		}
	}

	if (!found) {
		print("I couldn't find a zone you can farm safely with your current stats. Level up or boost your stats, "
			+ "or loosen jmm_minHitChance / jmm_maxHpLossPct if you have strong combat tools.", "red");
		if (REPORT_ONLY) set_location(start_location);
		return;
	}

	show_unlock_hints(mods.meat, mods.item, best.total);

	// 4. Buffs.
	string expr = build_expr(best_w, "");
	if (!REPORT_ONLY && BUFF_MODE != "none") {
		print("Step 4: adding meat buffs (" + BUFF_MODE + ")...", "blue");
		int n = apply_buffs(plan_buffs(expr, best, best_w, turns), mode == "run");
		if (n > 0) {
			mods.meat = numeric_modifier("Meat Drop");
			mods.item = numeric_modifier("Item Drop");
			best = evaluate(best.loc, mods.meat, mods.item);
		}
	}
	show_buff_plans(plan_buffs(expr, best, best_w, turns), mode == "run");

	// Summary.
	print_html("<b>Best spot: " + best.loc + "</b>, about <b>" + fmt0(best.total) + "</b> meat-equivalent per adventure ("
		+ fmt0(best.meat) + " meat + " + fmt0(best.items) + " in drops) with +" + fmt1(mods.meat) + "% meat"
		+ (best_w >= 0.01 ? " and +" + fmt1(mods.item) + "% item" : "") + ".");

	if (REPORT_ONLY) {
		set_location(start_location);
		print("Report only: your gear, familiar and buffs weren't changed.");
		return;
	}
	if (mode == "plan") {
		print("You're geared up. Adventure at " + best.loc + " yourself, or run 'meatimizer 50' (any number, or 'all') to farm it.");
		return;
	}
	farm(best, turns, expr, best_w);
}
