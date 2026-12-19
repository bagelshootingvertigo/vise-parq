# Changelog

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
