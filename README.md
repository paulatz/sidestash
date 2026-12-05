# SideStash

A KWin script for Plasma 6 that splits each screen into three vertical regions: a **left zone**,
a **center zone** and a **right zone**. You work in the center, and park windows at the sides as
live miniatures.

Developed for KWin 6.8.3 on Wayland.

```
┌────────┬──────────────────────────────┬────────┐
│        │                              │        │
│  left  │            center            │ right  │
│  zone  │   (maximize and tiling)      │  zone  │
│ ┌────┐ │                              │        │
│ │mini│ │                              │        │
│ └────┘ │                              │        │
└────────┴──────────────────────────────┴────────┘
```

![The script in action](https://github.com/paulatz/sidestash/blob/28737e22e7a84ba864a1db66c0452bcd62f0a873/Screencast_20261205_173659.webm)

## Features

### Window actions

| Action | Result |
|---|---|
| Maximize a window | It fills the center zone only |
| Drag to the left or right border of the center | It tiles to that half of the center |
| Same, near the top or bottom | It tiles to that quarter of the center |
| Drag to the top of the screen, above the center | It maximizes |
| Drag to the left or right screen edge | It is stashed: minimized, with a miniature left in its place |

An outline shows what will happen before you release. A window tiled by SideStash gets its
former size back when you drag it away.

Only ordinary application windows are affected, not dialogs or panels.

### Miniatures

| Action | Result |
|---|---|
| Click | The window is restored |
| Drag within or between side zones | The miniature is moved |
| Drag out of the side zones and release | The window is restored |

* A miniature is a live thumbnail with the application icon.
* Its size follows the window size: a window as wide as the center gives a miniature as wide as
  the side zone. A wider window is still limited to the zone width.
* A restored window returns to where it was before the drag, moved into the center if needed.
  A window that was maximized comes back maximized.
* Restoring from the task bar or with Alt+Tab also works.
* Miniatures follow their window's virtual desktops and activities, and are hidden while a
  fullscreen window is active on that screen.

### Persistent miniatures

With this option on, a miniature stays after the window is restored:

* Clicking it alternates between showing and minimizing the window.
* Dragging it out of the side zones removes it, and shows the window if it was minimized.
* Closing the window removes it.
* Stashing the same window again moves the existing miniature.

## Installation

### Requirements

Plasma 6 with `kpackagetool6`. You need the file `sidestash-0.4.1.kwinscript`.

### 1. Install and enable

From a terminal, in the folder containing the file:

```sh
kpackagetool6 --type=KWin/Script --install sidestash-0.4.1.kwinscript
kwriteconfig6 --file kwinrc --group Plugins --key sidestashEnabled true
```

Or graphically: **System Settings > Window Management > KWin Scripts > Install from File**, then
tick SideStash and click **Apply**.

### 2. Turn off KWin's edge tiling

KWin's own edge tiling competes with SideStash, you may want to disable it with:

```sh
kwriteconfig6 --file kwinrc --group Windows --key ElectricBorderTiling false
kwriteconfig6 --file kwinrc --group Windows --key ElectricBorderMaximize false
```

These settings are global, so they also apply to screens and edges where SideStash is off.
To keep tiling on a side with sidestash active, set the width of the stash to 0%.

### 3. Reload KWin's configuration

```sh
dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.reconfigure
```

## Options

Open **System Settings > Window Management > KWin Scripts**, then the configure button next to
SideStash.

| Option | Default | Description |
|---|---|---|
| Enable the left side zone | on | Off: no left zone, no stashing or border tiling on that side |
| Enable the right side zone | on | Same for the right side |
| Maximize windows to the center zone only | on | Off: windows maximize to the whole screen, as usual |
| Persistent miniatures | off | Miniatures stay, and clicking shows or minimizes the window |
| Left zone width | 15 % | 0 to 45 % of the usable screen width. 0 disables the side |
| Right zone width | 15 % | Same for the right side |
| Tiling distance around the center borders | 24 px | How close to a center border the pointer must be to tile |
| Stash distance from the screen edge | 24 px | How close to the screen edge the pointer must be to stash |
| Quarter-tile corner height | 20 % | Height of the top and bottom areas that give quarter tiles. 0 turns quarter tiling off |
| Maximize when dropped at the top of the center zone | on | Enables the top-edge maximize |
| Stash when dropped anywhere in a side zone | off | On: no need to reach the screen edge |
| Turn off on these screens | empty | Screen names, separated by commas or spaces |

The center zone takes the width left over by the two side zones. Zone settings apply to every
screen where SideStash is on.

### Turning it off on some screens

List your screen names with:

```sh
kscreen-doctor -o | grep "Output:"
```

In a line such as `Output: 2 eDP-1 693fee85-…`, the name is `eDP-1`. Enter only the name.
Names follow the connector, so check them again if a screen stops being excluded.

### When changes apply

Most changes apply to your next action, and existing miniatures update within about two seconds:

* Windows already maximized keep their size until you maximize them again.
* Miniatures on a disabled side move to the other side.
* If a screen has no active side, windows stashed there are restored.
* With persistence turned off, miniatures of windows currently shown are removed.

When a screen is off, or both of its sides are disabled, dragging and maximizing there are left
to KWin.

## Updating

```sh
kpackagetool6 --type=KWin/Script --upgrade sidestash-0.4.1.kwinscript
```

Then **log out and back in**. Until you do, KWin may keep running the old version.

## Uninstalling

```sh
kpackagetool6 --type=KWin/Script --remove sidestash
kwriteconfig6 --file kwinrc --group Plugins --key sidestashEnabled false
kwriteconfig6 --file kwinrc --group Windows --key ElectricBorderTiling true
kwriteconfig6 --file kwinrc --group Windows --key ElectricBorderMaximize true
dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.reconfigure
```

The last two `kwriteconfig6` lines turn KWin's edge tiling back on. Restore any stashed windows
before uninstalling, or get them back from the task bar afterwards.

## Known limitations

* Meta+arrow tiling and custom tile layouts still use the whole screen.
* The maximize animation may head to full width before the window settles in the center. KWin
  scripts cannot change the maximize area, so the window is resized just after being maximized.
* Scripts cannot disable the minimize animation, so a stashed window is made transparent while
  it minimizes.
* Miniatures are drawn above ordinary windows. With full-screen maximize, they cover the edges
  of maximized windows.
* Miniatures are lost when the session or script restarts. The windows remain in the task bar.
* Between two monitors, stashing on the shared border requires releasing within the stash
  distance of that border.

## Troubleshooting

Watch the messages while reproducing the problem:

```sh
journalctl --user -f | grep -iE "sidestash|kwin_scripting|qml"
```

Check the installed version:

```sh
grep '"Version"' ~/.local/share/kwin/scripts/sidestash/metadata.json
```

## Development

```
package/
  metadata.json
  contents/
    config/main.xml      option definitions and defaults
    ui/main.qml          window tracking, dragging, stashing
    ui/Miniature.qml     one miniature
    ui/geometry.js       zone and size calculations
    ui/config.ui         settings dialog
tests/
```

Run the tests with Node.js. They cover the calculations and the script logic against simulated
objects, not KWin itself:

```sh
node tests/geometry.test.js
node tests/lifecycle.test.js
```

Build the installable file:

```sh
cd package && zip -r ../sidestash-0.4.1.kwinscript metadata.json contents
```

## License

MIT.
