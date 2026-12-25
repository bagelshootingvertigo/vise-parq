<div align="center">

<p>
  <img src="assets/banner.png" alt="Parq: buy your own parking bays in the title" width="860" />
</p>

# Parq

**Buy your own parking bays in the multi-storey car parks of the title (PC `1.0.2.1`), right from your phone.**
*Pay once, park forever. Your bays become real garage spots of the game, with a reserved sign and your car's own plate on it.*

<p>
  <a href="https://github.com/bagelshootingvertigo/vise-parq/releases/latest"><img src="assets/badges/github-releases.svg" alt="Download on GitHub Releases" height="52" /></a>
  <a href="https://github.com/letilav0/VISE"><img src="assets/badges/requires-vise.svg" alt="Requires VISE 0.9.5" height="52" /></a>
  <img src="assets/badges/game-version.svg" alt="The title, PC 1.0.2.1" height="52" />
</p>

<p>
  <img src="assets/badges/alpha.svg" alt="Status: alpha test" height="52" />
  <a href="LICENSE"><img src="assets/badges/license-gpl3.svg" alt="Licensed under GPL-3.0" height="52" /></a>
</p>

<p>
  <a href="https://github.com/bagelshootingvertigo/vise-parq/releases/latest"><img src="https://img.shields.io/github/v/release/bagelshootingvertigo/vise-parq?include_prereleases&style=flat&label=Latest%20Release&labelColor=14161b&color=f8c22d&logo=github&logoColor=white" alt="Latest release" /></a>
  <a href="https://github.com/bagelshootingvertigo/vise-parq/releases"><img src="https://img.shields.io/github/downloads/bagelshootingvertigo/vise-parq/total?style=flat&label=Downloads&labelColor=14161b&color=2ee6c5&logo=github&logoColor=white" alt="Downloads" /></a>
  <img src="https://img.shields.io/badge/Car%20Parks-80-f8c22d?style=flat&labelColor=14161b" alt="80 car parks" />
  <img src="https://img.shields.io/badge/Languages-12-9b8cff?style=flat&labelColor=14161b" alt="12 languages" />
  <img src="https://img.shields.io/badge/Saves-Back%20them%20up!-ff5c5c?style=flat&labelColor=14161b" alt="Back up your saves" />
  <a href="https://github.com/bagelshootingvertigo/vise-parq/pulls"><img src="https://img.shields.io/badge/PRs-welcome-2ee6c5?style=flat&labelColor=14161b&logo=git&logoColor=white" alt="PRs welcome" /></a>
</p>

<p>
  <a href="#preview">Preview</a> •
  <a href="#features">Features</a> •
  <a href="#before-you-install-back-up-your-saves">Back up your saves</a> •
  <a href="#requirements">Requirements</a> •
  <a href="#install">Install</a> •
  <a href="#how-to-use">How to use</a> •
  <a href="#settings">Settings</a> •
  <a href="#known-issues-alpha">Known issues</a> •
  <a href="#contributing">Contributing</a>
</p>

</div>

---

> [!WARNING]
> **This is an alpha test.** Parq changes how the game handles garages: it adds **16 garages of its own** to the game's
> property tables, each with **20 car slots**, and the game writes them into your **story save**. Parq also keeps your
> bays in the save. **Back up your saves before you install it**, and keep that backup.
> See [Before you install: back up your saves](#before-you-install-back-up-your-saves).

> [!NOTE]
> **Together with [ViceGarage](https://github.com/vicegarage/vicegarage): use ViceGarage 0.3.1 or newer.** Both mods add
> garages to the same tables of the game. Since its 0.3.1, ViceGarage lets Parq go first and adds its lots to Parq's rows.
> Parq does not sell a bay that ViceGarage (or any other garage mod) already uses. Older versions of ViceGarage could make
> the game drop the cars kept in its garages from your save: update it, and back up your saves before you try the two together.

## Preview

<div align="center">
  <table>
    <tr>
      <td align="center" width="33%"><img src="assets/screenshots/car-parked.webp" alt="Getting out of a car in a Parq bay, with the message that it is parked" width="260" /><br /><sub><b>Get out and it is parked</b>, with the game's own message</sub></td>
      <td align="center" width="33%"><img src="assets/screenshots/car-kept.webp" alt="A car the game keeps in a Parq bay" width="260" /><br /><sub><b>Your car stays there</b>, also after you load your save</sub></td>
      <td align="center" width="33%"><img src="assets/screenshots/car-out.webp" alt="Driving the car out, with the message that it is removed from parking" width="260" /><br /><sub><b>Drive it out</b> whenever you like</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="assets/screenshots/garage-full.webp" alt="The game says that all parking spots have a vehicle" width="260" /><br /><sub><b>The game counts your bays</b> like its own garage's</sub></td>
      <td align="center"><img src="assets/screenshots/offer-star.webp" alt="A special offer at the top of the list, with a golden star" width="260" /><br /><sub><b>Special offers</b> on top, with a golden star</sub></td>
      <td align="center"><img src="assets/screenshots/offer-message.webp" alt="A message from Parq about a special offer" width="260" /><br /><sub><b>A message</b> when a special offer starts</sub></td>
    </tr>
    <tr>
      <td align="center" width="33%"><img src="assets/screenshots/phone-apps.webp" alt="Parq on the phone's app screen" width="260" /><br /><sub><b>Its own app</b> on your phone</sub></td>
      <td align="center" width="33%"><img src="assets/screenshots/splash.webp" alt="Parq's start screen" width="260" /><br /><sub><b>Start screen</b> with an animated barrier</sub></td>
      <td align="center" width="33%"><img src="assets/screenshots/floor-plan.webp" alt="A car park's floor plan with bays for sale and yours, each with its kind of offer" width="260" /><br /><sub><b>Floor plan</b> per level, with permanent, changing and special offers</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="assets/screenshots/buy.webp" alt="Buying a spot" width="260" /><br /><sub><b>Buy a spot</b> with game money</sub></td>
      <td align="center"><img src="assets/screenshots/my-spots.webp" alt="My spots: your empire with each car and plate" width="260" /><br /><sub><b>My spots</b>: your empire, cars and plates</sub></td>
      <td align="center"><img src="assets/screenshots/sign.webp" alt="The reserved sign at your spot with your car's plate" width="260" /><br /><sub><b>Reserved sign</b> with your car's own plate</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="assets/screenshots/notification.png" alt="The game's notification card with a message from Parq" width="260" /><br /><sub><b>Notification card</b> for a new message</sub></td>
      <td align="center"><img src="assets/screenshots/messages.webp" alt="Parq as a conversation in the phone's Messages app" width="260" /><br /><sub><b>Parq in Messages</b>, between your contacts</sub></td>
      <td align="center"><img src="assets/screenshots/message-pins.webp" alt="Parq's messages, each with the car park's map pin" width="260" /><br /><sub><b>Map pin</b> of the car park in every message</sub></td>
    </tr>
  </table>
</div>

---

## Features

- **A phone app in the game's own look.** Parq gets its own icon on the phone and is drawn into the phone's display like the game's own apps: cards, tabs (**My spots** and **Buy**), a start screen with an animated barrier, and its own sounds for every action (choose, move, switch tab, go back, buy, sell).
- **80 multi-storey car parks across Leonida.** Every multi-storey car park from the game's own car park list, with all its floors and rows of bays (bar Flamingo Lane Parking Deck, a police impound with no way in: nothing for sale there). Prices follow the area (5 price tiers, from about **$22,000** to **$125,000** per bay), the floor (the ground floor costs a bit more, the open top floor less) and how many neighbouring bays you could still buy.
- **Buy from anywhere, or go and look first.** The **Buy** tab lists the car parks by distance, with the number of free bays and the lowest price. Each car park has a **floor plan** per level that shows which bays are for sale, yours, or taken, and where you are.
- **Permanent, changing and special offers.** Each story save has its own bays for sale: permanent offers, changing offers that come and go over the in-game days, and special offers (whole sections, dear car parks) for a few in-game days, announced by a message from Parq. A special offer on now stands at the top of the list, with a yellow frame and a golden star behind the car park's name.
- **Safe with save editors.** Parq keeps a copy of your bays beside the saves. If a save editor drops Parq's part of a story save, the app offers your bays back with one press.
- **Messages from Parq.** With the plugin `vise-parq-sms`, Parq is a conversation in the phone's Messages app, with its picture, its messages and a dot while unread. A new message also shows the game's own notification card at the bottom right. Each message carries the game's own map pin of its car park, which you select to set your waypoint, as in the game's messages; once the offer is over, the pin says "Map Pin Expired". While a special offer is on, its car park shows on the map with Parq's icon.
- **Bays for sale stay free.** In car parks near you, the game parks none of its own cars in bays that are for sale or yours, so you can drive in and look.
- **Your bays become real garage spots of the game.** With the plugin `vise-parq-garage`, every car park you own bays in becomes a garage of the game: get out of your car in your bay and the game puts it away at once, with its own message. The garage counts when you register a car, the game keeps your cars there in its own save, offers them in its car delivery app and puts them out when you come back to the car park. Parq itself never spawns or saves a car.
- **A reserved sign with your plate.** Each bay of yours gets a "Permit Parking Only" sign at its head, placed clear of the wheel stop and kerb, with the **number plate of the car you parked there** (read with the plugin `vise-plate`, in the plate's own design). You can turn the plate off per bay.
- **My spots.** Your empire at a glance (what your bays are worth, how many, in how many car parks), each bay with its car and plate, a **route on the GPS** to it (the game's own blue waypoint, so taxis go there too), and **selling** (you get 80 % back).
- **Markers and map icons.** The game's own marker floats over bays near you (grey: for sale, teal: yours), and your car parks show on the map with their own icon.
- **Pays with game money.** Buying and selling go through your **BuckMe** account, the way the game books money, with the game's own money notice.
- **Saved with your story.** Your bays live in the story save, so every save keeps its own bays.
- **12 languages.** English, German, French, Spanish, Italian, Portuguese, Polish, Russian, Japanese, Korean, Chinese (simplified and traditional). Parq follows the game's language.

---

## Before you install: back up your saves

> [!CAUTION]
> Parq is an **alpha**. It changes game behaviour that ends up in your story save:
>
> - **More garages than the game has.** `vise-parq-garage` adds 16 garages to the game's tables of items, prices, awards and places, and gives them **20 car slots each** (the game's own two-car garages have 2). The game saves your cars in them like in any garage.
> - **Parq's own data in the save.** Your bays, their cars and plates are stored inside the story save (as `vise_spothog`).
>
> If you later remove Parq, or a bug hits, a save made with Parq may show garages or cars that the game alone does not know.

**So, before the first start with Parq:**

1. Close the game.
2. Copy your **whole save folder** somewhere safe. Where it is depends on your runner, see its README.
3. Also copy `bin\scripts\.data\` from your VISE folder, if you have it.
4. Keep this backup. If anything goes wrong, close the game and copy it back.

---

## Requirements

- **The title for PC, build `1.0.2.1`.** On any other build the garage plugin turns itself off, and so does `vise-plate`.
- **[VISE](https://github.com/letilav0/VISE) 0.9.5 or newer** (`VISE-Runner-Bundle-0.9.5-windows-x64.zip`). Parq comes as one VISE package (`packages\vise_parq\`), and it uses VISE's:
  - Luau runtime `plugins\vise-luau.asi`
  - streaming layer `plugins\vise-vfs.asi` (for the sign and plate models in `mods\stream\`)
  - UI kit in `scripts\lib\` (`ui_kit_draw.luau` and the files it loads)

Everything else is in the release zip: the package with Parq's script, pictures, sounds and two of its plugins, **`vise-plate.asi`** (plates on the sign) and **`vise-parq-sms.asi`** (Parq's messages and their notification card); the garage plugin **`vise-parq-garage.asi`**, which stays in `plugins\` (see below); and the sign and plate models.

Parq needs no other mod. With ViceGarage, use ViceGarage **0.3.1 or newer** (see the note at the top).

Alongside [PandaMart](https://github.com/Leering/PandaMart) (v7): PandaMart sells the game's own garages and keeps its hangar and homes in files of its own, so it uses none of the tables or game functions Parq changes. Parq's garages just do not show in PandaMart's own garage list.

## Install

The game must be closed: while it runs, the files are locked.

1. **Back up your saves** (see [above](#before-you-install-back-up-your-saves)).
2. Install **VISE 0.9.5 or newer** as its own instructions say. You now have a `bin\` folder with the runner `.exe`, `scripts\` and `plugins\`.
3. Download **`vise-parq-<version>.zip`** from the [Releases](https://github.com/bagelshootingvertigo/vise-parq/releases) page.
4. Copy the contents of its `bin\` folder into your VISE `bin\` folder:

   ```
   bin\packages\vise_parq\            Parq itself: vise.mod.json, scripts\, assets\, plugins\
   bin\plugins\vise-parq-garage.asi   the garage plugin
   bin\mods\stream\addon\            the sign and plate models
   ```

   The garage plugin stays a loose file in `plugins\`: VISE loads the plugins of packages after the loose ones, and ViceGarage has to find Parq's garage plugin there to let it go first.

5. Start the game through VISE. `vise.log` (next to the runner) should show:

   ```
   vise-parq-garage: loaded 0.3.6 on game build 1.0.2.1
   vise-plate: loaded 0.2.2, title 1.0.2.1 found
   vise-parq-sms: loaded 0.2.9
   vise_parq: 0.4.4 loaded: 80 car parks
   vise_parq: phone icon added
   ```

### Update

Your bays stay in your saves through every update.

**From 0.4.0 or newer** (Parq in `packages\vise_parq\`):

1. Close the game.
2. Copy the new zip's `bin\` folder over yours and replace every file.
3. Start the game and check the lines in `vise.log` above.

**From 0.3.9 or older** (Parq as loose files in `scripts\` and `plugins\`): Parq has moved into one package, so the old files must go.

1. Close the game. Update VISE to **0.9.5 or newer** first.
2. **Delete the old Parq files:**

   ```
   bin\scripts\vise_parq.luau
   bin\scripts\lib\vise_parq_*      (all of them: .luau, .png, .wav)
   bin\plugins\vise-plate.asi
   bin\plugins\vise-parq-sms.asi
   ```

   `bin\plugins\vise-parq-garage.asi` stays: the new zip replaces it.

   Keep `bin\scripts\.data\vise_parq.json`: that is where your bays are kept.
3. Copy the new zip's `bin\` folder into your VISE `bin\` folder and replace every file.
4. Start the game and check the lines in `vise.log` above.

If old files are left behind, VISE uses the package and skips them, and the app reminds you to delete them (the list is in `vise.log`).

**Errors after an update?** Most come from old and new files mixed. Check that the files above are gone, that `vise.log` shows the versions above, and that VISE is 0.9.5 or newer. If it still fails, open an issue with your `vise.log`.

### Uninstall

> [!WARNING]
> **More than 40 registered cars?** The game alone only has room for 40 (both characters' cars and the ones in use); Parq raises that to 400 while it runs. If you start and save without Parq, the cars that find no room are gone. Back up your saves and get down to 40 cars first.

Close the game and delete `bin\packages\vise_parq\`, `bin\plugins\vise-parq-garage.asi` and the `vise_*` models in `bin\mods\stream\addon\`. Saves made with Parq may still hold its garages and cars: if the game acts up, go back to the backup from before Parq.

---

## How to use

1. **Open Parq** from its icon on your phone.
2. **Buy:** pick a car park (nearest first), switch levels on its floor plan, choose a free spot and buy it. Parq tells you when a bay is wide enough for both doors.
3. **Park:** drive into your bay and get out. The game puts the car away into your garage at once and says so at the top right, as in its own garages, also for a car you took off the street. The sign shows the car's plate, and the car is there again when you load the save.
4. **My spots:** see all your spots, set a **route** to one, turn the **plate on the sign** on or off, or **sell** it.

Use the phone's own buttons to move, choose and go back. Left and right switch between **My spots** and **Buy**.

## Settings

Settings sit at the top of `bin\packages\vise_parq\scripts\vise_parq.luau` (`SETTINGS`). You don't need to touch them:

| Setting | Default | What it does |
| :--- | :--- | :--- |
| `language` | `"auto"` | `"auto"` follows the game; or one of `en de fr es it pt pl ru ja ko zh zt` |
| `plate_default` | `true` | a new bay shows its car's plate on the sign |
| `markers` | `true` | the game's marker over bays near you (grey: for sale, teal: yours) |
| `near` | `300` | metres: car parks this near keep their bays free of the game's cars |
| `sign_near` | `110` | metres: signs of your bays stand this near |
| `max_signs` | `16` | at most this many signs at once, nearest first |

---

## Known issues (alpha)

- **ViceGarage older than 0.3.1.** Together with an older ViceGarage, the game can drop the cars in ViceGarage's garages from the save. Update ViceGarage to 0.3.1 or newer.
- **Dark streak on the sign.** At some sun angles the reserved sign and its pole show a dark vertical streak or a dark side. It is a model problem (the sign model is built mirrored); a fix is in work.
- **No collision on the sign.** You and cars pass through the sign's pole: the sign model has no collision shape yet.
- **The message card can wait.** The notification card of a Parq message comes only when the game's own card queue is free. While the game holds back a card of its own (for example until you move again), Parq's waits; after 2 minutes it is dropped, and the message is still in the phone.
- **Garages only on `1.0.2.1`.** The garage plugin works on the game's memory layout of build 1.0.2.1 and stays off on any other build. Bays can then still be bought, but the game does not keep cars in them.
- **Controller in the app.** The app reads the pad through XInput, as VISE does: Xbox pads (and pads that show up as one) work. A PlayStation pad without an XInput layer may do nothing in the app; keyboard and mouse always work. When you open the app, `vise.log` says which controller VISE reads (`vise_parq: controller: …`): please add that line to your issue.
- Found something else? Please open an [issue](https://github.com/bagelshootingvertigo/vise-parq/issues) with your `vise.log`.

---

## Contributing

**PRs are very welcome!** Bug fixes, new languages, better models, nicer UI: open an issue or a pull request.

```
packages\vise_parq\vise.mod.json                      the VISE package: entry script and plugins
packages\vise_parq\scripts\vise_parq.luau             the app (phone UI, buying, signs, markers, saves)
packages\vise_parq\scripts\lib\vise_parq_core.luau    rules without the game: prices, bays, sign spots, words
packages\vise_parq\scripts\lib\vise_parq_parks.luau   the 80 car parks (generated from the game's car park list)
packages\vise_parq\scripts\lib\vise_parq_plates.luau  the game's plate designs
packages\vise_parq\scripts\lib\vise_parq_words.luau   all texts in 12 languages
packages\vise_parq\assets\                           pictures and sounds
plugins\vise-parq-garage\                            Parq's bays as garages of the game (closed source, only its licence here)
plugins\vise-plate\                                  C++ plugin: reads a car's number plate
plugins\vise-parq-sms\                               C++ plugin: Parq's messages in the phone and their notification card
plugins\common\                                      what the plugins share (a check for old copies)
tests\                                               Luau tests for the core and the app's flow
tools\                                               how the art and sounds were made
```

- **Plugins:** `plugins\<name>\build.cmd` builds `build\<name>.asi` with Visual Studio 2022 (C++ desktop tools) against the VISE SDK in `third_party\vise-sdk`. `vise-plate` and `vise-parq-sms` go into `packages\vise_parq\plugins\`, `vise-parq-garage.asi` into the runner's `plugins\`: its source is not public, take the file from the release zip. `tools\make_release.py` builds the release zip (put that `.asi` into `plugins\vise-parq-garage\build\` first).
- **Tests:** copy VISE's `ui_kit_*.luau` from its `scripts\lib\` into `packages\vise_parq\scripts\vise-lib\`, then run from `packages\vise_parq\scripts\` with a Luau runner that has `__load_script`:
  ```
  luau_runner ..\..\..\tests\core_test.luau lib
  luau_runner ..\..\..\tests\flow_test.luau .
  ```

---

## License and credits

Parq is free software under the **[GNU General Public License v3.0](LICENSE)**: our scripts, the plugins `vise-plate` and `vise-parq-sms`, sounds, pictures and tools.

**Not covered by the GPL: the garage plugin.** `vise-parq-garage` is closed source from version 0.3.4 (Parq 0.4.0-alpha) on and has [its own licence](plugins/vise-parq-garage/LICENSE.txt): use it with Parq for free, but do not change it or put it into other mods. It is a program of its own that Parq's script talks to over VISE's events, and as the owner of Parq's code we allow passing the two on together as the unchanged release zip. Its versions up to 0.3.3 stay under the GPL in this repository's history.

**Not covered by the GPL: content from the game.** The sign and plate models (`mods\stream\addon\`) and the plate pictures (`vise_parq_plates.png`) are built from the title's own files and belong to their owner. They are therefore **not in this repository**, only in the release zip, and need your own copy of the game.

- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script extender Parq runs on; its SDK is in `third_party\vise-sdk`.
- The idea of turning bays into real garages of the game comes from vicegarage; `vise-parq-garage` is written from scratch.

Parq is a fan project, not made or endorsed by the title's developer or publisher.
