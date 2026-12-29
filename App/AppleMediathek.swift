import Kern
import MusicKit
import SwiftUI
import UIKit

/// Apple-Music-Mediathek einmalig lesen (auf dem iPhone, MusicKit) und von Ohrwurm mit der Sammlung abgleichen lassen.
/// Das Ergebnis zeigt, was da ist, was fehlt und was sich nicht zuordnen ließ; Fehlendes lädt Ohrwurm auf Wunsch nach und nach.
struct AppleMediathekView: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.scenePhase) private var phase
    @State private var stand: Ohrwurm.AppleAbgleich?
    @State private var meldung: String?
    @State private var liest = false
    /// Gilt über die Ansicht hinaus: Wer sie verlässt und neu öffnet, startet keinen zweiten Lauf.
    @MainActor private static var laeuftSchon = false
    @MainActor private static var hintergrund = UIBackgroundTaskIdentifier.invalid

    @MainActor private static func hintergrundEnde() {
        guard hintergrund != .invalid else { return }
        UIApplication.shared.endBackgroundTask(hintergrund)
        hintergrund = .invalid
    }

    var body: some View {
        List {
            Section {
                Text("Ohrregal liest deine Apple-Music-Mediathek und die Wiedergabelisten auf diesem iPhone und lässt sie von Ohrwurm mit deiner Sammlung abgleichen. Geladen wird nur, wenn du das unten einschaltest. Das Ergebnis liegt auf deinem Server und ist nur mit deinem Konto zu sehen. Lieder, die daraus geladen werden, stehen wie alle Wünsche für alle sichtbar in der Wunschliste.")
                    .font(.callout)
                Button { Task { await lesen() } } label: {
                    Label(stand == nil ? "Mediathek lesen und abgleichen" : "Erneut lesen (nur Neues)", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(liest)
                if (stand?.gesamt ?? 0) > 0 {
                    Button("Übertragene Mediathek vom Server löschen", systemImage: "trash", role: .destructive) { Task { await loeschen() } }.disabled(liest)
                }
                if let meldung { Text(meldung).font(.caption).foregroundStyle(Farben.textGedaempft) }
            }
            if let s = stand, s.gesamt > 0 {
                Section("Ergebnis") {
                    zeile("Lieder", s.gesamt)
                    zeile("Schon in deiner Sammlung", s.da)
                    zeile("Fehlen", s.fehlt)
                    zeile("Schon gewünscht", s.gewuenscht)
                    zeile("Nicht zuzuordnen", s.unklar)
                    if s.laeuft || s.offen > 0 {
                        HStack { ProgressView(); Text("Abgleich läuft, \(s.offen) noch offen").font(.caption) }
                    }
                }
                if let laden = s.laden {
                    Section {
                        Toggle("Fehlende nach und nach laden", isOn: Binding(get: { laden }, set: { an in Task { await fehlendeLaden(an) } }))
                    } footer: {
                        Text("Jede Nacht bis zu \(s.jeNacht ?? 20) Lieder, zuerst die aus deinen Wiedergabelisten. Oft kommt gleich das ganze Album mit.")
                    }
                }
                if let listen = s.wiedergabelisten, !listen.isEmpty {
                    Section("Wiedergabelisten") {
                        ForEach(listen, id: \.name) { l in zeile(l.name, l.da, von: l.gesamt) }
                    }
                }
                liste("Fehlen", s.fehlendeLieder)
                liste("Nicht zuzuordnen (nicht mehr bei Apple oder eigene Dateien)", s.unklareLieder)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Farben.hintergrund)
        .navigationTitle("Apple-Music-Mediathek")
        .task(id: phase == .active && !liest) {
            // Nur Zahlen abfragen, solange Ohrwurm abgleicht (auch nach der Rückkehr in die App); die Lieder einmal am Ende.
            guard phase == .active, !liest, let dienst = sitzung.musikwunsch else { return }
            while let neu = try? await dienst.ohrwurmAppleStand(kurz: true), neu.offen > 0 {
                stand = neu
                try? await Task.sleep(for: .seconds(5))
            }
            if let neu = try? await dienst.ohrwurmAppleStand() { stand = neu }
        }
    }

    private func zeile(_ text: String, _ zahl: Int, von: Int? = nil) -> some View {
        HStack { Text(text); Spacer(); Text(von.map { "\(zahl) von \($0) da" } ?? "\(zahl)").foregroundStyle(Farben.textGedaempft) }
    }

    @ViewBuilder private func liste(_ titel: String, _ lieder: [Ohrwurm.AppleLied]?) -> some View {
        if let lieder, !lieder.isEmpty {
            Section("\(titel) (\(lieder.count))") {
                ForEach(lieder.prefix(300), id: \.self) { l in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.titel).lineLimit(1)
                        Text([l.kuenstler, l.album].compactMap { $0 }.joined(separator: " · ")).font(.caption)
                            .foregroundStyle(Farben.textGedaempft).lineLimit(1)
                    }
                }
                if lieder.count > 300 { Text("… und \(lieder.count - 300) weitere").font(.caption).foregroundStyle(Farben.textGedaempft) }
            }
        }
    }

    private func fehlendeLaden(_ an: Bool) async {
        do {
            try await sitzung.musikwunsch?.ohrwurmAppleLaden(an)
            if let neu = try await sitzung.musikwunsch?.ohrwurmAppleStand() { stand = neu }
        } catch { meldung = error.deutsch }
    }

    private func loeschen() async {
        do {
            try await sitzung.musikwunsch?.ohrwurmAppleLoeschen()
            stand = nil
            meldung = "Gelöscht. Deine Musik und deine Apple-Music-Mediathek bleiben, wie sie sind."
        } catch { meldung = error.deutsch }
    }

    private func lesen() async {
        guard let dienst = sitzung.musikwunsch else { return }
        guard !Self.laeuftSchon else { meldung = "Die Mediathek wird gerade schon gelesen."; return }
        Self.laeuftSchon = true
        liest = true
        defer { liest = false; Self.laeuftSchon = false }
        // Verlässt man die App, gibt iOS noch etwas Zeit; sonst bricht das Übertragen mit „Keine Internetverbindung“ ab.
        Self.hintergrund = UIApplication.shared.beginBackgroundTask(withName: "Apple-Mediathek") { Self.hintergrundEnde() }
        defer { Self.hintergrundEnde() }
        guard await MusicAuthorization.request() == .authorized else {
            meldung = "Ohne Zugriff auf Apple Music geht es nicht. Erlauben unter Einstellungen → Ohrregal → Apple Music und Medien."
            return
        }
        do {
            // Schlüssel wie bei Ohrwurm: Titel|Künstler|Album; Wiedergabelisten werden den Liedern zugeordnet.
            var lieder: [String: [String: Any]] = [:]
            func merke(_ titel: String, _ kuenstler: String, _ album: String?, _ dauer: TimeInterval?, _ isrc: String?, liste: String? = nil) {
                let k = [titel, kuenstler, album ?? ""].joined(separator: "|").lowercased()
                var l = lieder[k] ?? ["titel": titel, "kuenstler": kuenstler, "album": album as Any, "dauer": dauer as Any, "isrc": isrc as Any, "listen": [String]()]
                if let liste, var listen = l["listen"] as? [String], !listen.contains(liste) { listen.append(liste); l["listen"] = listen }
                lieder[k] = l
            }
            meldung = "Lese Lieder …"
            var seite = try await MusicLibraryRequest<Song>().response().items
            while true {
                for s in seite { merke(s.title, s.artistName, s.albumTitle, s.duration, s.isrc) }
                meldung = "Lese Lieder … \(lieder.count)"
                guard seite.hasNextBatch, let weiter = try await seite.nextBatch() else { break }
                seite = weiter
            }
            meldung = "Lese Wiedergabelisten …"
            var listen = try await MusicLibraryRequest<MusicKit.Playlist>().response().items
            while true {
                for p in listen {
                    guard var spuren = try await p.with([.tracks]).tracks else { continue }
                    while true {
                        for t in spuren { merke(t.title, t.artistName, t.albumTitle, t.duration, t.isrc, liste: p.name) }
                        guard spuren.hasNextBatch, let weiter = try await spuren.nextBatch() else { break }
                        spuren = weiter
                    }
                }
                guard listen.hasNextBatch, let weiter = try await listen.nextBatch() else { break }
                listen = weiter
            }
            // In Stapeln an Ohrwurm (Größengrenze des Dienstes)
            let alle = Array(lieder.values)
            for start in stride(from: 0, to: alle.count, by: 200) {
                meldung = "Übertrage \(min(start + 200, alle.count)) von \(alle.count) …"
                stand = try await dienst.ohrwurmAppleLieder(Array(alle[start..<min(start + 200, alle.count)]))
            }
            Self.hintergrundEnde()   // Übertragen fertig, abgleichen tut Ohrwurm allein
            meldung = "\(alle.count) Lieder übertragen. Ohrwurm gleicht jetzt auf dem Server ab (etwa 2–3 Sekunden je Lied). Du kannst die App schließen, das Ergebnis steht beim nächsten Öffnen hier."
        } catch {
            meldung = "Abgebrochen: \(error.deutsch) Bitte Ohrregal geöffnet lassen, bis „übertragen“ erscheint, und erneut lesen (nur Neues)."
        }
    }
}
