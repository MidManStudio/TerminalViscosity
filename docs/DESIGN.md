# Terminal Viscosity: the locked design

This is the design of the game as the owner has stated it. It is the one place to look before building anything of the economy, the building, water, dispensers or chemistry, so that a new session does not have to be told again.

How to read it:

- **Locked** means the owner said it. It changes only when the owner says so.
- **Proposed** means it was worked out here to fill a gap, and waits for the owner's yes.
- **Open** means nothing has been decided, and nothing should be built on a guess.

What is built today is in `docs/ARCHITECTURE.md` and `client/docs/client.md`. This file is about where the game is going.

## The game in short

**Locked.** A multiplayer-first 3D water-balloon fight whose balloons hold liquid chemicals that the player makes in a lab. The lab is its own mode: fill balloons, paint them, keep up to three in a loadout, burn the ones that are not wanted. The arena is a coliseum where the loadout is what is thrown. Around the two modes is an economy: buy, build, repeat, make money, play against other people, and sell what is made.

## The building

**Locked.** The lab is one room of a whole building. The building has futuristic gate doors and corridors, a shop, a firing range or test ground, and a broker. For performance a place exists only while the player is in it, so the building needs culling and loading of places.

**Built.** The building is the lab, a hallway 36 m long and 6 m wide and 4.2 m high, and three rooms off the hallway named after the shop, the firing range and the broker. Each is a scene of its own, so each exists only while the player is in it. A door is walked into: its leaves slide apart, easing, over half a second when the player comes within 3 m and shut again when they go past 4 m, and going into its floor takes the screen black for 0.4 s while the player walks on through the doorway, lets the place go, makes the other and brings the screen back over 0.4 s, with the player coming out of the door of the other place that leads back, which is open (`building.odin`). The lab keeps what is on its counters while the player is out through a door. The shop and the range have nothing in them. The broker's room has a counter along its north wall, where a vessel is handed over, and a board beside it, where the contract is posted. A vessel in the hands goes through a door with the player, and is in their hands again on the other side, in the hallway, in the rooms and in the lab. Not seen on a phone.

**Open.** What is in the rooms and what each is for, how big each is, whether a door should be a vestibule that cycles with the load behind it and not a fade, and how much of a room is kept when the player leaves it.

## The economy

**Locked.** Buy, build, repeat, and make money. The player plays against other people and sells what is made. Dispensers are bought. Chemicals are bought wholesale from the shop. Chemicals and mixtures are unlocked before they can be bought or used. The broker buys what the player makes.

**Open.** Every price. How an unlock is earned or paid for. What the broker pays and how it decides. What the other players do in the economy, and whether anything is shared between players.

## The balloon fight

**Locked.** The player carries a basket of balloons in the left hand and throws with the right. Throwing needs aim assist. There is no slide. Movement is stepping left, right, forward and back, in the manner of shadow boxing, because a jetpack is planned. The jetpack gives quick dashes on the ground and manoeuvres in the air. Special launchers for balloons are planned as well, a slingshot and a lancer gun. Dying must be much easier in the lab than in the arena: nothing heals by itself, toxic chemicals kill slowly, and the player has to go and heal up by hand.

**Locked, the controls of the jetpack and the dash.** The jetpack is a second tap of the jump button that is held. The dash is a button of its own that shows up from the walking stick: when the stick is dragged all the way out in a direction, a button appears, and pressing it dashes that way.

**Built.** In the arena: walking, jumping, a charged throw, hit points, knock-out and three bots, a jetpack and a dash with the controls above. The jetpack climbs while the second tap is held, on a tank of fuel that burns while it pushes and fills on the floor, with a thin fuel bar on the screen and fire under the feet of whoever burns. The dash goes forward, back, left or right as the stick pointed, on the ground or in the air, for 2.4 m, with a wait before the next one, and its button is bright when a dash can start and dim while it waits. A basket is carried in the left hand: it sits at the bottom of the view, left of the middle, with the balloons of the loadout in it, side by side in the order of their slots, and the one in the right hand is missing from its place. A balloon that is thrown is used up, and an empty basket fills again by itself after 2 s with the balloons the match started with, and a reload button does the same early for a basket that is short. The bots dash out of the way of a balloon, about half the time, and fly on the jetpack for a moment every few seconds. A throw is bent toward a player near where it is aimed, with the arc and the lead worked out for how hard it was charged, and a ring shows who it will be bent toward. A player who is knocked out is no longer gone at once: the world says how, from the balloon or from the burning or the acid that did it, and a melted body melts into a puddle while any other falls over and lies for a moment, on fire if it was burned. A gas stays as a cloud where it burst, as wide as it reached, for 4 s, and puts its statuses on whoever is in it every half second. In the lab: nothing heals by itself, as the owner said. A reaction that goes wrong poisons the player as well as hurting them, by what is in the liquid and how near they are, with the hood holding back four fifths of it as of the damage. A poison takes up to 2 hit points a second off, for good, until the first aid cabinet takes it out (`health.odin`). The cabinet restores full health at once and takes any poison out, with a 30 s wait before it can be used again (`gear.odin`). The word poisoned shows under the health bar and the screen is tinted green while a poison is in the player. Not seen on a phone.

**Not built.** The launchers. In the lab, poison comes only from a spatter or a blast, and not from a spill on the floor or the fumes of the oven, and health and poison stand still while the player is out through a door. The ways of dying that the owner has not described are shown as the plain fall, and the kinds of balloon that need smoke, a flood, a cold or a loss of oxygen are not built, since the harm has no such status. The jetpack only climbs: steering in the air is the walk, as on the floor, and nothing is said yet about a dash costing fuel, about flying over the wall of the arena, or about what a jetpack does in the lab.

## How a balloon bursts

**Locked.** A balloon changes when it lands: some splash, some explode and some turn to gas, and what each does depends on its kind.

- Splash kinds: regular; acidic, which melts the player on death; impact; exothermic, which sets the player on fire like a Molotov; endothermic, which freezes.
- Exploder kinds: push back; toxic, which leaves fumes; endothermic, which strips the oxygen away; freeze.
- Gas kinds: toxic; smoke; freeze; burn; one that makes a flood; one that confuses.

**Built.** A burst carries a compound, a volatility from 0 to 1, a radius, and the state and kind that the thrower said the balloon becomes, worked out in `burst.odin` from the whole mixture in the balloon: a gas if the mixture is at or over its boiling point, an explosion if it is volatile enough, a splash if neither, and the kind from the strongest status of its harm, and then how it kills. The arena draws a splash, a blast and a cloud of gas differently, and the slot line and the hook line say what a balloon will become. What a balloon does to a player comes from the harm of its mixture (`throw_harm_of`): the damage of its compounds by their share, once at the burst and less the farther the player is, and up to two statuses, which land on whoever is in reach at full strength. A gas takes no hit points off at the burst and only puts its statuses on. Burning and corroding take hit points off every second, 10 at full power, choking stops the player throwing, and drowsy slows their walk by up to half, each for as long as the status lasts. A gas stays as a cloud where it burst, as wide as it reached, for 4 s, and puts its statuses on whoever is in it every half second, the thrower too. Six of the fifteen kinds cannot happen yet, because the harm vocabulary has no cold, no flood and no loss of oxygen. Not seen on a phone.

**Locked (the owner said yes).** The mixture in the balloon decides both, so that the lab teaches the arena and nobody designs fifteen effects by hand: the volatility and the boiling point of the mixture decide whether it splashes, explodes or turns to gas, and the harm of its compounds decides the kind.

**Open.** What each status does per second and for how long, what each death looks like, and how fumes, fire and flood are drawn on a phone. And whether the thrower should be spared by their own gas cloud, and what each state does besides the damage and the statuses.

## Bets and the money loop

**Locked.** The balloon fight is a competition between labs. Before a match the players place bets of fixed amounts, against another team or one against one. The more is bet, the more is paid back, and a smaller bet pays less. The money loop is: make chemicals in the lab and sell them to companies, in bulk or as a fixed amount that a buyer asks for; buy more supplies; improve the lab and its productivity; later automate parts of it. Customising the lab guy is a maybe. Raw materials and chemicals are bought and used up, and what is left over becomes the balloons for the fights.

**Locked (the owner said yes to each of these).**

- A player with no money and no ammo needs a way back, such as cheap basic balloons that are always on offer, or the broker lending against later sales.
- Buyers ask for an amount at a purity by a time, so that selling is a goal and purity matters. The pages already carry purity bands, unlocks, temperatures and catalysts.
- Bets come in fixed amounts, so they double as brackets, with matches between labs of a similar tier.

**Locked (the owner said each of these in his own words).**

- A knock-out in the lab costs money: the player is healed up and the cost is taken from their account, so that players try to avoid dying or end up in debt.
- A player in debt can take a loan to buy supplies or to place bets and try to make the money back. Deeper in debt, the player has to sell off lab equipment or the like. The game must never become unplayable from debt, but depth must have consequences.
- A product goes to the broker by hand: the player carries the vessel through the doors to the broker's room.
- A contract's deadline is a countdown in real minutes that stops while the game is closed.

**Built (money-1).** A balance that begins at 200 and can go below zero, saved in a file of its own (`tv_money.mdix`) and shown at the top left, red and as "owe" below zero. A knock-out in the lab costs 50. The broker's room has a board with one contract on it at a time, which the player accepts, and which starts a clock of 600 s that runs in every scene and stops while the game is closed; a contract that runs out is replaced by the next at no cost. At the counter, the vessel in the player's hands is handed over: the whole of it is taken and the vessel is left empty in their hands. It pays the contract's reward if the contract was accepted and the vessel holds enough of what it asks for, made, at the purity; otherwise it pays the price of the day for what was made, and what was poured from a bottle is worth nothing. The grab button says what it would do and what it would fetch before it is pressed. Two contracts take turns, dilute sulfuric acid and ethyl acetate, and the tests make each from the real reactions. Not seen on a phone.

**Built.** The shop is started: a counter in the shop room sells medikits for $20, which the first aid cabinet uses up, one to a heal. It holds 5, and a new player has 1.

**Not built.** Loans, selling off equipment, bets and payouts, prices for the raw chemicals, which are free for now so that making and selling is all profit, a cost for a contract that runs out, and any bill for dying in the arena.

**Proposed.** These two wait for the owner's answer. The sale half of the second is built.

- A won bet has to pay more than the same balloons would sell for, or fighting never pays.
- The smallest loop to build first is one contract, one sale, one fight with one bet, then back to the lab.

**Open.** Every amount, payout and price, what is lost on a defeat, and what automation does.

## Bots and the training center

**Locked.** Real multiplayer will use what Tower-Of-Babylon uses for networking. For now the arena has bots, and they will become a training center that helps the player get better at shooting. The bots have to be fair enough to hit, all the more once the jetpack exists.

**Built.** A bot sees some of the balloons that come at it and not others, reacts late and rests after a sidestep (see `bot.odin` in `client/docs/client.md`). The numbers are first guesses and have not been tried against a person.

**Open.** The levels of the training center, what it rewards, and how it is entered.

## The stations

**Locked.** Already in the lab: glassware (beakers, conical flasks and other vessels), cold and hot baths, the balloon fill unit, the balloon disposal unit, the chemical dispensers, the drawing station, the balloon loadout rack.

**Locked.** To be added: a proper sink, a shelf for catalysts, an electrolysis station, a distillation station, an incinerator and waste disposal unit, a furnace, a centrifuge, emergency gear (a ballistic shield, a fire extinguisher, a gas mask, goggles), an oven and a freezer.

**Not in the owner's list, added at his request later:** the vial racks, the first aid cabinet, the scale and the shelves of bottles, built in `lab-1`.

**Built.** The loadout rack and the first aid cabinet hang on a wall and can be picked up and hung again on the north, the south or the bottle wall, as the other stations can be on the counters (`wall_things.odin`). The owner chose those three walls. Not seen on a phone.

**Open.** What each new station does, in detail, beyond what the chemistry below says. How the emergency gear is worn or placed, and what each piece protects from.

## Dispensers and the dispenser wall

**Locked.**
- A dispenser is bought, goes into the inventory, and is then placed on the dispenser wall by the player.
- The wall has a limited number of slots. It can take other mountable things as well as dispensers, in case more is added.
- Placing uses the drag and drop system that the building of things will use, with placing things and blueprints.
- It is one kind of dispenser, not one for each chemical. The player buys wholesale chemical from the shop and fills the dispenser with it. The dispenser has a gauge.
- Water is the exception: it has no dispenser. It comes from the sink.

**Open.** The number of slots. How big a wholesale container is and what it costs. What happens when a dispenser holds one chemical and the player wants another. How the gauge reads.

## Water and the sink

**Locked.**
- Water has purity: ordinary sink water, distilled water, all the way to ultra pure water.
- Water has no dispenser. It is fetched from the sink.
- The sink also has soap, for washing hands, and for fetching water.
- The player can purify water, by distilling it, in a mini-game that is played to reach specific levels of purity.

**Proposed.**
- Purity is a number from 0 to 1 that every liquid in a vessel carries, not only water. The bands of it have names, and reactions can ask for a band. For water the bands are sink water (below 0.5), distilled water (0.5 up to 0.95) and ultra pure water (0.95 and over). The bands live in the page of the compound (see `docs/REACTIONS.md`), so they can be moved by editing data.
- Sink water comes out of the tap at a fixed purity inside the sink band. Pouring two lots of the same compound together gives the mean of the two purities, weighted by volume.
- The mini-game is a thing of the distillation station, the water still. It has two stages, which the owner chose: hold the heat in a band, then switch the receiver to catch the clean middle of what comes over. Skill decides between distilled and ultra pure water.

**Open.**
- What washing hands does. Nothing in the game yet needs clean hands.
- The numbers of the mini-game: the band, the times and how strictly ultra pure is judged.
- Whether purity is shown as a number, as a band name, or both.
- What the sink's soap is for beyond washing hands.

## Chemicals

**Locked.**
- Each chemical is unlocked before it can be bought and used.
- Each chemical has its own page of reactions, a matrix of what it does with another chemical, and with two or more others. A combination can be of 2 up to n chemicals.
- The products have names of their own in the game and are real-world chemicals.
- A product has an unsafe meter and a reactivity. Some are enhanced by catalysts. Some are extracted by electrolysis. Some need a specific temperature to react safely.
- The page of a chemical says what a catalyst does for it, what electrolysis gives, what changes with ultra pure, distilled or sink water, and what changes when it is cold or hot.
- The player is not expected to remember all this: the UI has books.
- The start has 3 chemicals, 4 with water.
- The first four are water, acetic acid, ethanol and sulfuric acid.

**Proposed** (`docs/REACTIONS.md`): the format of the pages, written as DixScript, and the rules by which the game reads a vessel against them.

**Open.**
- The chemicals after the first four, and the products of the first four that need pages of their own (ethyl acetate, diethyl ether, ethylene, acetic anhydride and the rest of what the draft pages name).
- What a mix does when the player has not unlocked its reaction.
- How the books look and how a page is found in them.
- How the server learns the pages, since damage and volatility are worked out there.

## Reaction levels

**Locked.** A chemical is at most two reactions away from the base chemicals. Combining base chemicals into something new is reaction level 1. Combining that product with another chemical into something else is reaction level 2. There is no level 3. Most chemicals only ever reach level 1, and which ones reach level 2 depends on the chemical.

**Proposed.** Every compound page says its level: 0 for a base chemical, which is bought or fetched, 1 for what a reaction of base chemicals makes, and 2 for what a reaction makes that has a level 1 product among its inputs. A level 2 chemical starts no reactions. A reaction of any number of chemicals, from 2 up to n, is one level. A base chemical that comes out of a reaction, such as the water of an esterification, is a by-product and does not count. Electrolysis counts as one level. `scripts/check_chem.py` enforces all of it.

**Open.** Whether electrolysis should count as a level, and whether a catalyst should.

## How liquids look

**Locked.** Liquids are coloured differently from one another, so that a player can tell them apart in the glass. A compound gets a base colour and a seed for a procedural liquid shader, which gives it a small effect of its own.

**Proposed.** A page carries the base colour, the seed, how clear the liquid is, an effect (none, shimmer, swirl, bubbles or oily) and the strength of the effect. A mix is drawn in the blend of its ingredients' colours by volume, with a pattern whose seed is made from theirs. The checker refuses two compounds that share a seed, or whose colours are less than 40 steps apart in RGB.

**Open.** The shader itself, which is not written, what each effect looks like, and how the seed of a mix is made.

## What is not decided at all

- How the shop, the broker and the blueprints look and work.
- How multiplayer connects to the building and the economy.
- The player character, which the owner will make by hand.
- Combat beyond the assumptions in `docs/OPEN_DECISIONS.md`.
- What each kind of balloon does per second, and what each kind of death looks like.
- The numbers of bets, payouts, prices and contracts.

## Where the rest is

- What is built and how: `docs/ARCHITECTURE.md`, `client/docs/client.md`.
- Assumptions made in code that the owner has not confirmed: `docs/OPEN_DECISIONS.md`.
- The format of chemical pages, and the rules of mixing: `docs/REACTIONS.md`.
