import EjektrCore
import ServiceManagement
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.disks.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "eject").font(.title).foregroundStyle(.secondary)
                    Text("No disks to eject").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            ForEach(model.disks) { disk in
                if disk.id != model.disks.first?.id { Divider() }
                DiskView(model: model, disk: disk)
            }
            Divider()
            Footer(model: model)
        }
        .padding(14)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct DiskView: View {
    @ObservedObject var model: AppModel
    let disk: Disk

    private var status: DiskStatus { model.status[disk.id] ?? DiskStatus() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "externaldrive.fill").foregroundStyle(.secondary)
                Text(disk.name).font(.headline).lineLimit(2)
                Spacer()
                if status.busy != nil { ProgressView().controlSize(.small) }
                Button(hasApps ? "Save, Close & Eject" : "Eject") {
                    hasApps ? model.closeAppsAndEject(disk) : model.eject(disk)
                }
                .buttonStyle(.borderedProminent)
                .disabled(status.busy != nil)
            }
            if model.alertedDisk == disk.id {
                Label("macOS couldn’t eject this disk.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
            if let text = status.busy ?? status.message {
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if status.blockers.isEmpty {
                Text("Nothing seems to be using it.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(status.blockers) { blocker in
                BlockerRow(model: model, disk: disk, blocker: blocker, status: status)
            }
        }
    }

    private var hasApps: Bool { status.blockers.contains(where: \.isApp) }
}

private struct BlockerRow: View {
    @ObservedObject var model: AppModel
    let disk: Disk
    let blocker: Blocker
    let status: DiskStatus

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            icon.resizable().scaledToFit().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(blocker.name)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).truncationMode(.middle)
                    .help(blocker.files.joined(separator: "\n"))
                if let note = status.notes[blocker.id] {
                    Text(note).font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            button.controlSize(.small).disabled(status.busy != nil)
        }
    }

    @ViewBuilder private var button: some View {
        switch blocker.kind {
        case .protected: EmptyView()
        case _ where status.stuck.contains(blocker.id):
            Button("Force Quit…", role: .destructive) { confirmForceQuit() }
        case .app:
            Button("Save & Close") { model.close(blocker, on: disk) }
        case .process:
            Button("Stop") { model.close(blocker, on: disk) }
                .help("Ends this command. Anything it hasn’t written yet is lost.")
        }
    }

    private var icon: Image {
        if blocker.isApp, let image = NSRunningApplication(processIdentifier: blocker.id)?.icon {
            return Image(nsImage: image)
        }
        if case .protected = blocker.kind { return Image(systemName: "gearshape") }
        return Image(systemName: "terminal")
    }

    private var detail: String {
        if case .protected(let reason) = blocker.kind { return reason }
        var parts: [String] = []
        if case .process(let host?) = blocker.kind { parts.append("Running in \(host)") }
        if let first = blocker.files.first {
            let name = (first as NSString).lastPathComponent
            parts.append(blocker.files.count == 1 ? "Using \(name)" : "Using \(name) and \(blocker.files.count - 1) more")
        }
        return parts.isEmpty ? "Using this disk" : parts.joined(separator: " · ")
    }

    private func confirmForceQuit() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Force quit “\(blocker.name)”?"
        alert.informativeText = "Any unsaved work in it will be lost."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Force Quit").hasDestructiveAction = true
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn { model.forceQuit(blocker, on: disk) }
    }
}

private struct Footer: View {
    let model: AppModel
    @AppStorage(Prefs.popUpKey) private var popUp = true
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        HStack {
            Button { model.refresh() } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                .buttonStyle(.borderless)
            Spacer()
            Menu {
                Toggle("Open when macOS can’t eject a disk", isOn: $popUp)
                Toggle("Open at Login", isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin))
                Divider()
                Button("Quit EJEKTR") { NSApp.terminate(nil) }
            } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel("Settings")
        }
    }

    private func setOpenAtLogin(_ on: Bool) {
        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}
