# Roadmap

What's left and what's planned for RealScore, roughly in order. [docs/SCORING.md](docs/SCORING.md) has the details and the open questions behind each item. Finished work is listed in [CHANGELOG.md](CHANGELOG.md).

## Tuning

- [ ] Tune the stat weights on real characters across classes and specs. Most started as Classic-era estimates.
- [ ] Confirm the tank crit-immunity target in Forever. It is 440 defense for now: 300 base at level 60, plus 140.
- [ ] Confirm the stat keys for crit, defense, MP5, Expertise and ranged-only hit.
- [ ] Check the spec scales against reference gear (pre-raid and raid best-in-slot sets per spec), and confirm Forever's item budget for healing and spell damage.

## Milestones

- [ ] Healing readiness: confirm the model's spell and mana numbers in game, add the crafted pre-raid items once their stats are in the logs, and drop the "experimental" label.
- [ ] Casters: spell damage thresholds after the hit cap.
- [ ] Melee and tanks: the Expertise cap, once Forever's Expertise unit is known.
- [ ] Tanks: an effective-health threshold (stamina and armor).
- [ ] More raid attunements as WoW Forever adds raids that need one (only Onyxia's Lair so far).
- [ ] Feral Druids: separate cat (melee) and bear (tank) milestones. The tree counts as melee for now.
- [ ] Best-in-slot milestones: a star for gear within reach of the spec's pre-raid best-in-slot set (e.g. 90% of its RealScore), and another for its raid best-in-slot set.

## Scoring

- [ ] Enchants with no numbers in their text (Crusader, Fiery Weapon, ...): a table of their stats by enchant ID.
- [ ] Count item set bonuses.
- [ ] Item tooltips: compare an off-hand when you wear a two-hander.
- [ ] Read talents in game languages other than English.

## Publishing

- [ ] Also publish to Wago Addons and WoWInterface ([docs/RELEASING.md](docs/RELEASING.md#later-other-sites)).
