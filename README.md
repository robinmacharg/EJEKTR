<img src="docs/images/icon.png" width="128" alt="EJEKTR icon: an eject symbol lifting off a disk drive">

# EJEKTR

A macOS menu bar app for "The disk couldn't be ejected because…". It shows what is using a disk, offers to save and
close it, and then ejects the disk.

<img src="docs/images/panel.png" width="400" alt="EJEKTR's panel for a disk called Interviews, listing QuickTime Player with a Save & Close button and a tail command with a Stop button">

- **See what's in the way:** apps, commands running in a terminal, and system processes, with the files they have open.
- **Close it safely:** apps are asked to save and quit. Nothing is force-quit unless you confirm it.
- **Works with macOS's own dialog:** when macOS says it can't eject a disk, EJEKTR opens a panel for that disk.

## Install

Needs macOS 14 or later, on Apple silicon or Intel.

1. Download `EJEKTR-x.y.z.zip` from the [latest release](https://github.com/robinmacharg/EJEKTR/releases/latest) and
   unzip it.
2. Move **EJEKTR** to your Applications folder and open it. macOS will block it, because the app isn't notarized by
   Apple.
3. Open **System Settings > Privacy & Security**, scroll down to the message about EJEKTR, and click **Open Anyway**.

You only need to do step 3 once per version. If you would rather not, [build it yourself](docs/development.md).

An eject icon appears in the menu bar. If it doesn't, the menu bar may be full, or a tool such as Bartender may have
hidden it. Open EJEKTR again from Spotlight or Finder to see its panel instead.

## Use

Click the menu bar icon to see each external disk, disk image and network volume, and what is using it.

| Shown as | Button | What it does |
| --- | --- | --- |
| App | Save & Close | Asks the app to save its documents and quit. The app may still ask about documents that were never saved. |
| Command | Stop | Ends that one command, not the terminal or editor it runs in. Anything it hasn't written yet is lost. |
| System item | none | Explains what it is. Finder, Spotlight and other users' processes are never closed. |

**Save, Close & Eject** closes all the apps, then ejects the disk if no apps are left. It doesn't stop commands, so stop
those first.

**Force Quit** appears only for something that didn't close when asked, and always asks you to confirm.

A disk with several volumes is shown as one entry, because they all eject together.

### Settings

In the gear menu:

- **Open when macOS can't eject a disk:** on by default.
- **Open at Login:** off by default.

### Permissions and privacy

The first time EJEKTR closes each app, macOS asks whether it may control that app. If you decline, EJEKTR asks the app
to quit normally, and the app itself asks about unsaved work.

It needs no other permission. EJEKTR makes no network connections and collects nothing.

## Known limits

- Processes belonging to the system or other users can be missed until an eject is refused, and can't be closed from
  EJEKTR.
- EJEKTR doesn't dismiss the macOS dialog. Click OK on it yourself.
- Failures that macOS shows no dialog for, such as `diskutil eject` in a terminal, don't open the panel.
- The macOS dialog can stay up after its disk has gone. While an old one is showing, a slow eject of another disk can
  open the panel by mistake. It closes again when that eject finishes.
- Save & Close depends on each app supporting the standard "quit and save" request. This has been tested with a small
  document app, but not yet with a range of real ones. Please
  [report](https://github.com/robinmacharg/EJEKTR/issues) any that misbehave.

## More

- [How it works](docs/how-it-works.md)
- [Building, testing and releasing](docs/development.md)

## License

[MIT](LICENSE)
