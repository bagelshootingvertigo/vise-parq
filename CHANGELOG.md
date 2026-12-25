# Changelog

## 0.4.4-alpha

### Bug fixes

- **The app opens again, and cars are put away again:** when you walked or drove into a bay with a permanent offer while the app was closed, Parq's script stopped with an error (`attempt to index nil with 'codepoint'` in `vise.log`). From then on the app did not open and cars were not put away, until you restarted the game. In Parq since 0.3.9.
- The plugins are unchanged.

## 0.4.3-alpha

### Bug fixes

- **Cars are put away after loading far from home:** after loading a save, Parq's garages did nothing until you had been near one of the game's own garages once. Until then a car left in your bay was not put away: no `parked` message, the map kept its last-car icon, and the car could be gone later.
- **After changing the character:** putting cars away could fail in the same way until you had been near one of the game's own garages again.
- **Bays far from the middle of their car park:** Parq recognised a car park only within 70 m of its middle, and 994 of its 14,157 bays are further away or nearer to the next car park. Now your bays count, not the middle.
- **Deep bays:** in bays that are deeper than usual, a car right at the front or the back was not put away.
- **No more flood of `first-chance exception 0xc0000005 at vise-parq-sms.asi` lines:** while Parq looked for the game's notification cards, it tried many numbers that only looked like memory addresses. Every wrong one was caught, so nothing crashed, but the runner logged them (over 2 million in one player's session on Linux) and each one cost time. Parq now asks Windows which memory is there before it reads, so the wrong ones are skipped and the search is much faster.
- New plugin versions: `vise-parq-garage` 0.3.6, `vise-parq-sms` 0.2.9. `vise-plate` is unchanged.

## 0.4.2-alpha

### New

- **Room for up to 400 registered cars:** the game itself only has room for 40, counting both characters' cars and the ones in use, and one more is never made. With enough Parq bays you could not fill them all. Parq now raises that to 400 when the game starts.
- **Full car parks show all their cars:** the game can make only 8 stored cars at once, so in a car park with more of your cars some stayed away until you came back. Parq raises that to 128.
- **Car delivery app:** the game's list has room for only 32 rows in one place and can crash with more cars than that. Parq raises that to 512.

These limits were first found by the makers and players of [ViceGarage](https://github.com/vicegarage/vicegarage), which raises them too: thank you! With both mods installed, the first one makes the room and the other leaves it.

> **With more than 40 registered cars, don't start the game without Parq (or another mod that makes this room).** The game alone has no room for them, and the cars that find none are gone at the next save. Back up your saves before you remove Parq.

- New plugin version: `vise-parq-garage` 0.3.5. The other plugins are unchanged.

## 0.4.1-alpha

### Bug fixes

- **No crash in the Messages app after loading again:** when you loaded a story save a second time without restarting the game and then opened the Messages app, the game could crash. The Messages app is a new one after each load, and `vise-parq-sms` still used parts of the old one. It now looks them up again after a load and checks them before each use. If something is not as expected, Parq's messages stay away instead.
- **Map pins after loading again:** the map pin in Parq's messages did nothing after you loaded a save a second time, so no waypoint could be set. The game takes all map icons away with a load; Parq now sees that and sets them anew, the markers over the bays too.
- The notification card of a new message is secured the same way, and comes again when the game did not show it (for example because it was still loading).
- New plugin version: `vise-parq-sms` 0.2.8. The other plugins are unchanged.

## 0.4.0-alpha

### New

- **Cars are kept in your bays:** get out of a car in one of your bays and the game puts it away into the bay's garage at once, with its own message at the top right (`… parked`), as in its own garages. It works with your own cars and with cars you took off the street, and the car is still there after saving and loading. Drive it out and the game says `… removed from parking`; when all your bays in a car park have a car, the game tells you that too.
- **Your bays survive save editors:** a save editor (such as Save Garage) writes the story save anew and drops Parq's part of it, so your bays and your save's offers were gone. Parq now keeps a copy of your bays beside the saves (`scripts\.data\vise_parq.json`, the last 5 playthroughs). When a story save without Parq's part loads, the app opens on My spots and offers them back with one press, the save's offers included; "Start fresh here" leaves the save without them. The copy starts with this version: bays lost to a save editor before cannot come back.
- **Golden star for special offers:** a car park with a special offer on now has a golden star behind its name, in the Buy list and on its own page.
- **Reminder about old files:** when files of an older Parq are left beside the package, the app reminds you to delete them and `vise.log` lists them.
- **Update guide:** the README and every release now say how to update, with the files to delete when you come from 0.3.9 or older.

### Changes

- **Parq is a VISE package now.** Parq sits in `packages\vise_parq\` (its script, pictures, sounds, `vise-plate` and `vise-parq-sms`), beside the sign and plate models in `mods\stream\addon\`. Only the garage plugin `vise-parq-garage.asi` stays in `plugins\`: VISE loads the plugins of packages after the loose ones, and ViceGarage has to find it there to let Parq's garages go first. Your bays stay: they are kept in the same place as before.
- **Needs VISE 0.9.5 or newer** (before: 0.8.0).
- **Special offers on top:** a special offer that is on now stands at the top of the Buy list and of its floor's bays, with a yellow frame round it.
- **Nothing for sale in the police impound:** Flamingo Lane Parking Deck is a police impound with no way in, so Parq no longer sells bays there (79 car parks with bays for sale). A bay bought there before stays yours and can be sold as usual.
- `vise.log` says which car the game keeps in which of your bays, for bug reports.
- New plugin versions: `vise-parq-garage` 0.3.4, `vise-plate` 0.2.2, `vise-parq-sms` 0.2.7.
- `vise-parq-garage` is closed source from this version on, with its own licence. Everything else of Parq's code stays under the GPL-3.0.

### Bug fixes

- **The app no longer stops working:** with 0.3.9, Parq's app could stop opening some time after a load, with `Luau execution budget exceeded` in `vise.log`. Parq did too much at once, for example after a load or when the game's day changed, and VISE stops a script that does. The work is now spread out and done once per save. The offers themselves stay the same.
- **No strange cars in your bays:** the game could put cars of another garage out on your bays, frozen and even onto a car parked there.
- **Cars from your bays drive off:** a car the game kept for you is no longer stuck in place when you get in.
- Bays of offers that start on a new day are kept free of the game's own parked cars at once (before, only after the next change to your bays).
- `vise-plate` works with newer VISE versions again.

## 0.3.9-alpha

- **Messages from Parq in the phone:** the new plugin `vise-parq-sms` 0.2.6 puts Parq into the phone's Messages app as its own conversation (picture, messages, a dot while unread). A new message shows the game's own notification card at the bottom right, with Parq's name, picture and text. It works in every save, without a message of the game before. Each message carries the game's own map pin of its car park: select it to set your waypoint, as in the game's messages. Once the offer is over, the pin says "Map Pin Expired". While a special offer is on, its car park has a Parq blip on the map. Opening the chat marks the messages read and sets no route by itself. Nothing of it goes into the save.
- **Together with ViceGarage:** Parq works together with ViceGarage 0.3.1 or newer, which lets Parq's garages go first and adds its lots to the same tables of the game. Older versions of ViceGarage could make the game drop the cars kept in its garages from your save: update it.
- **No bay twice:** `vise-parq-garage` 0.3.3 reads which parking spots other mods' garages use (ViceGarage's lots, and any other garage mod that adds places to the game), and Parq does not sell a bay on such a spot.
- **The bay's message goes away:** the line at the bottom of the screen in a bay for sale (`Spot 3 · For sale $20,500 · Parq`) is taken away when you leave the bay and after its time. Before, the game kept it as the current objective: it came back with the HUD button and stood on the map.
- "For sale" with a capital in that line.
- **Every story save its own bays for sale:** up to 0.3.8 nearly every save got the same 248 bays for sale (with the big seeds of real saves, the random numbers lost their precision and always started the same). Now the seed counts. Saves made with Parq get a new offer once; the bays you own stay yours.
- **Three kinds of offers, picked from a pool:** the seed lays out a pool of bays per save, and each group in it has a kind, shown in the list:
  - **Permanent offer:** for sale all the time, about 115 bays in about 40 car parks.
  - **Changing offer:** each group comes for 2 to 6 in-game days at a time and comes back after 6 to 14, on its own; about 55 are there on a day.
  - **Special offer:** whole sections of 5-6 bays side by side and part of the dearest car parks. One at a time, for 3 to 7 in-game days, the next one 1 to 4 days later, at random. Parq sends you a message when one starts and on its last day, and the car park says "Special offer" in Buy.
  Everything follows from the save's seed and the game's date: random, but the same for a save every time, and nothing to wait for in real time (an in-game day is about 2 hours of play).

## 0.3.8-alpha

- **Signs the right way round:** a row standing in one line with another row (beside it, not behind it) no longer decides which side is the back. Before, the sign of such rows could face the wall; 340 rows in all car parks were affected, among them a bay at Saltmarsh Parking Deck.
- **The right car in your bay:** Parq knows your cars per story save. The game gives the cars of another save the same ids, so a car from one save could show up in a bay of another with the wrong model and plate.
- **Cars without a plate:** a car with no plate (some bikes, or a plate taken off) is your bay's car without a plate after a few tries, instead of Parq trying to read it every 3 seconds.
- **No stray sign parts:** a plate or holder that was asked for and taken off again before the game made it, and the parts of a sign from an earlier run of the script, are taken away. Before, they could stand beside the sign at an odd angle.
- The sign's pole asks the game for collision; the sign model does not have a collision shape yet, so you still walk through it (see known issues).

## 0.3.7-alpha

- **No more flickering plate on the sign:** a car standing in your bay that the game's garage does not hold (yet) keeps its plate on the sign. Before, seeing the car and the game's garage took turns putting the plate on and off, and Parq saved your bays each time. Once the car drives off, the plate comes off as before.

## 0.3.6-alpha

- **Controller in the log:** when you open the app, `vise.log` says which controller VISE reads, its type and whether through SDL3 or XInput (`vise_parq: controller: connected, type dualsense, read through sdl3, …`). The line comes again only when that changes. If the app does not react to your pad, please send this line with your issue.

## 0.3.5-alpha

- **Garages for everyone** ([#1](https://github.com/bagelshootingvertigo/vise-parq/issues/1)): `vise-parq-garage` 0.3.1 no longer needs the game's item tables to have exactly the size of the game it was made on. That size differs between players (the add-ons the game is given), and on any other size the plugin turned itself off, so bays did not count as garage spots and the car limit stayed the same. It now checks the table itself (sorted, the garage it copies in it, room for its rows) and says in the log when the size differs.
- **Route as the game's waypoint:** the route from the app is now the game's own blue waypoint with the normal GPS line, set the way the map sets it. Before it was a pink mission route, which taxis like RydeMe mixed up with your waypoint. Selling or arriving takes the waypoint away only if it is still the one Parq set.

Known issues: as in 0.3.4, plus the controller note in the README (pads without XInput).

## 0.3.4-alpha (first public alpha)

The first public test version of Parq.

- Phone app in the game's own look: My spots and Buy tabs, floor plans per level, start screen, own sounds for choose, move, tab switch, back, buy and sell.
- 80 multi-storey car parks with prices by area, floor and free neighbours.
- Bays for sale and your own stay free of the game's cars near you.
- Your bays become garage spots of the game (`vise-parq-garage` 0.3.0: 16 garages, 20 car slots each).
- Reserved sign at each bay, clear of wheel stops and kerbs, with the plate of the car parked there (`vise-plate` 0.2.1).
- Route on the GPS, plate on the sign on or off, selling (80 % back).
- Game markers over bays near you and map icons for your car parks.
- Pays through the BuckMe account (VISE 0.8.0 booking).
- Bays saved in the story save; 12 languages.
- A car the game left frozen in your own bay is freed when you sit in it.

Known issues: a dark streak on the sign at some sun angles; garages only on game build 1.0.2.1.
