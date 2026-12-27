# How it works

The logic is in the `Core` Swift package, and the menu bar app in `App` is a thin layer over it.

| File | Job |
| --- | --- |
| `Volume.swift` | Lists volumes worth offering, and works out which physical disk each is on |
| `BlockerScanner.swift` | Finds processes using a volume |
| `Blocker.swift` | Turns processes into apps, commands and system items |
| `Closer.swift` | Asks things to close, and force-quits when told to |
| `Ejector.swift` | Ejects a disk |
| `EjectFailureDetector.swift` | Notices macOS's own eject failures |
| `ProcessTable.swift` | Looks up details of a process |

## Choosing disks

A volume is offered if it is ejectable, removable or not internal. External SSDs often report neither of the first two.
Anything on the startup disk is left out.

An APFS volume sits on a synthesized disk, so its own "whole disk" isn't the one that gets ejected. `VolumeLister` walks
up the I/O Registry to the real one, and volumes sharing it are grouped.

## Finding what is using a disk

`proc_listpidspath` returns every process with an open file, working directory or mapped file on the volume. Processes
that only watch for changes are excluded, because they don't prevent an eject. `lsof` then supplies file names. If it
fails or takes over five seconds, only the names are lost.

If an eject is refused, macOS names one process responsible. That process is added to the results, as an unprivileged
scan can miss it.

## Working out what to show

`BlockerResolver` is a pure function of the process table, so it can be tested without real processes.

- A helper inside an app's bundle counts as the app. Ten browser helpers become one row.
- A command started from an app stays a command, labelled "Running in…". Quitting a whole editor to end one `tail` would
  be the wrong fix.
- Finder, the Dock, Spotlight, system agents and other users' processes are shown with an explanation and no button.

## Closing

- **Apps** are sent a quit Apple event with the "save: yes" option, the same as AppleScript's `quit saving yes`. If
  permission is refused or the app doesn't understand it, the app gets a normal quit request.
- **Commands** get `SIGTERM`. Interactive shells ignore that, so they get `SIGHUP`, as when a terminal window closes.

EJEKTR waits up to 60 seconds, since an app may be asking about unsaved work. It checks each process's start time before
signalling it, in case the process has exited and its ID has been reused.

## Noticing macOS's dialog

There is no public notification for this, so two signals are combined:

1. DiskArbitration tells interested apps about each unmount attempt, and which volume it is for. EJEKTR always approves.
   It answers on its own queue, because macOS holds the unmount until it does.
2. The dialog belongs to a system process, `UnmountAssistantAgent`. EJEKTR checks whether that process has a window on
   screen. Its process can outlive the dialog, so the process alone proves nothing.

If the volume is still mounted at least a second after the attempt and the dialog is showing, the eject has failed.
EJEKTR looks for 15 seconds after each attempt and is otherwise idle. Its own ejects are ignored.

`UnmountAssistantAgent` is an internal part of macOS, so a future version could break this feature. Nothing else depends
on it.
