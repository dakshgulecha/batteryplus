<p align="center"><img src="docs/icon.png" width="110" alt="Battery+ icon"></p>
<h1 align="center">Battery+</h1>
<p align="center">A replacement for the macOS battery icon that shows how much power your Mac is actually drawing.</p>
<p align="center"><a href="https://dakshgulecha.github.io/batteryplus/">See it in action</a></p>

<p align="center"><img src="docs/screenshot.png" width="760" alt="The Battery+ menu while charging, with the charger's power breakdown, and on battery"></p>

## See how much power you're drawing

A 65 W charger doesn't always deliver 65 W. Open **Charging Speed** in the menu to see, live:

- **Charger's maximum:** what the charger is rated for.
- **Limit agreed with Mac:** the most your Mac and the charger have settled on.
- **Drawn from charger:** what your Mac is pulling right now.
- **Running the Mac:** how much of that the Mac itself uses.
- **Powering USB devices:** how much goes to anything plugged into it.
- **Into battery:** what's left to charge the battery.

A graph shows how the charging speed changes over time. On battery, you see how fast it's draining instead.

## Other features

- **Battery icon:** looks like the original, or hand-drawn in crayon, with the percentage inside.
- **Time estimates:** when it will finish charging or run out.
- **Charge limit:** anywhere from 10% to 100% on macOS 27, or charge to full just once.
- **Battery health:** maximum capacity, how many mAh it holds now and when new, charge cycles, condition and temperature.
- **Menu bar options:** show watts, time left or temperature next to the icon. Choose them in **Settings**.
- **Energy use:** see which apps use the most, and quit them.
- **Low Power Mode:** turn it on or off from the menu.
- **Caffeinate:** stops your Mac from sleeping when you leave it alone.

## Supported Macs

Any MacBook Air, MacBook Pro or MacBook Neo with **Apple silicon** and **macOS 14 or later**. Limiting charge to 80% or more needs macOS 26.4 or later, and limits below 80% need macOS 27.

## Install

1. Download the zip from Releases and open it.
2. Move **Battery+** to Applications and open it.
3. macOS will block it, because it isn't notarized by Apple. Go to **System Settings > Privacy & Security** and click **Open Anyway**.
4. Follow the setup window to hide the original icon and allow Low Power Mode and charge limits.

## Charge limits below 80%

macOS only lets you pick 80% or more. Battery+ saves a lower limit in the same place, and macOS follows it.

- If your battery is above the limit, your Mac uses the battery until it reaches it, even while plugged in.
- A new limit can take a few minutes to start.
- The limit belongs to macOS, so it stays on when Battery+ is closed.

## Privacy

Battery+ doesn't connect to the internet or collect any data.

Switching Low Power Mode and setting limits below 80% need an administrator, so macOS asks for your password once. This installs a small helper that can only set the charge limit, and a rule that lets your account use it and switch Low Power Mode without a password. Nothing else is allowed.

## Uninstall

Set the charge limit to 80% or higher first, or your Mac will keep the lower one. Then move Battery+ to the Trash and remove the rule and the helper:

```bash
sudo rm -f /etc/sudoers.d/batteryplus-$(id -u) /Library/PrivilegedHelperTools/batteryplus-limit
```

## Build

Needs Apple's Command Line Tools.

```bash
./build.sh
```

Battery+ uses some undocumented parts of macOS, so an update could break a feature. If something stops working, please open an issue.

## Licence

[MIT](LICENSE)

The website's lettering is Davy's Crappy Writing by D. Rakowski, and isn't covered by the MIT licence.
