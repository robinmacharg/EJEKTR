# EJEKTR

A macOS menubar app for "The disk couldn't be ejected because…". It shows what is using a disk, offers to save and
close it, and then ejects the disk.

When macOS puts up its own "couldn't be ejected" dialog, EJEKTR notices and opens a panel for that disk.

## Build and run

Needs macOS 14 or later, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
xcodebuild -project EJEKTR.xcodeproj -scheme EJEKTR -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/EJEKTR.app /Applications/
open /Applications/EJEKTR.app
```

Builds are ad-hoc signed by default. macOS then treats each rebuild as a new app and asks for permissions again; see
`Config/Signing.xcconfig` for using your own identity.

## Using it

Click the eject icon in the menu bar to see each external disk and what is using it. If the icon isn't there, because
the menu bar is full or a tool such as Bartender has hidden it, open EJEKTR again from Spotlight or Finder instead.

| Shown as | Button | What it does |
| --- | --- | --- |
| App | Save & Close | Asks the app to save its documents and quit. The app may still ask about documents that were never saved. |
| Command | Stop | Ends that one command, not the terminal or editor it runs in. |
| System item | none | Explains what it is. Finder, Spotlight and other users' processes are never closed. |

**Save, Close & Eject** closes all the apps, then ejects if nothing is left. It does not stop commands; do that
individually. **Force Quit** is offered only for something that didn't close when asked, and always confirms first.

A disk with several volumes is shown as one entry, because they all eject together.

### Permissions

- **Automation:** the first time EJEKTR closes each app, macOS asks whether it may control that app. If you decline,
  EJEKTR uses a normal quit, and the app asks about unsaved work itself.
- Nothing else. Finding what uses a disk and noticing the macOS dialog need no permission.

The gear menu has settings for opening at login and for opening when macOS can't eject a disk.

## How it works

- **Finding what's in the way** (`BlockerScanner`): `proc_listpidspath` lists processes using a volume, leaving out
  event-only watchers, which don't stop an eject. `lsof` adds file names. If an eject is refused, the process macOS
  blames is added too.
- **Making sense of it** (`BlockerResolver`): helper processes are folded into their app. A command run from a terminal
  is reported as itself.
- **Closing** (`Closer`): apps get a quit event with "save: yes". Commands get SIGTERM, except shells, which ignore
  that and get SIGHUP. Process start times are checked so a reused PID is never signalled.
- **Spotting the macOS dialog** (`EjectFailureWatcher`): DiskArbitration announces each unmount attempt. If the volume
  is still mounted a moment later and `UnmountAssistantAgent`, which owns the dialog, has a window up, the eject failed.

## Tests

```sh
cd Core
swift test --parallel
```

`EjektrCoreTests` is pure logic. `EjektrIntegrationTests` creates small temporary disk images and holds files on them
with a helper program, then checks finding, closing and ejecting.

## Limits

- Processes belonging to root or other users can be missed until an eject is refused, and can't be closed from here.
- EJEKTR doesn't dismiss the macOS dialog; press OK on it yourself.
- Failures that macOS doesn't show a dialog for, such as `diskutil eject` in a terminal, don't open the panel.
- "Save & Close" depends on the app honouring the standard save option. The tests check this with a small document app
  that sends itself the same event. Sending it from EJEKTR to another app, which needs the Automation permission, has
  not been tested yet.
- The macOS dialog can stay up after its disk has gone. While an old one is showing, a slow eject of another disk can
  open the panel by mistake; it closes again when that eject finishes.
- `UnmountAssistantAgent` is an internal part of macOS, so a future version could break dialog detection. The rest of
  the app doesn't depend on it.
