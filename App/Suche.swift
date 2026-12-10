import Kern
import SwiftUI

struct SucheView: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.client) private var client
    @State private var text = UserDefaults.standard.string(forKey: "suchtext") ?? ""
    @State private var ergebnis: Suchergebnis?
    @State private var hoerbuecher: [Hoerbuch] = []

    var body: some View {
        ErgebnisAnsicht(ergebnis: ergebnis, hoerbuecher: hoerbuecher)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Farben.hintergrund)
            .safeAreaInset(edge: .bottom) {
                // Nichts gefunden? Gleich wünschen: Hörbuch/Hörspiel (Audible) und Musik (Ohrwurm, sonst Lidarr).
                // Hörbuch zuerst, wenn die Treffer Hörbücher sind.
                let hoerbuch = sitzung.dienstDa && sitzung.hoerbuchClient != nil
                let musik = sitzung.dienstDa && (sitzung.ohrwurmDa || sitzung.lidarrDa)
                if text.count >= 2 && (hoerbuch || musik) {
                    VStack(spacing: 6) {
                        Text("„\(text)“ fehlt?").font(.caption).foregroundStyle(Farben.textGedaempft)
                        HStack {
                            if hoerbuch && !hoerbuecher.isEmpty { hoerbuchKnopf }
                            if musik {
                                NavigationLink(value: sitzung.ohrwurmDa ? Ziel.ohrwurm(text) : Ziel.musikwuensche(text)) {
                                    Label("Musik wünschen", systemImage: "music.note").frame(maxWidth: .infinity).padding(.vertical, 8)
                                }
                            }
                            if hoerbuch && hoerbuecher.isEmpty { hoerbuchKnopf }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                }
            }
            .navigationTitle("Suchen")
            .safeAreaInset(edge: .top) { Suchfeld(prompt: sitzung.hoerbuchClient != nil ? "Musik und Hörbücher" : "Künstler, Alben, Titel", text: $text) }
            .task(id: text) {
                guard text.count >= 2 else { ergebnis = nil; hoerbuecher = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                async let buecher = sucheHoerbuecher(text)
                ergebnis = try? await client.sucheUnscharf(text)
                hoerbuecher = await buecher
                Protokoll.geteilt.merke("suche", wert: text)
            }
    }

    private var hoerbuchKnopf: some View {
        NavigationLink(value: Ziel.hoerbuchWuensche(text)) {
            Label("Hörbuch wünschen", systemImage: "book").frame(maxWidth: .infinity).padding(.vertical, 8)
        }
    }

    /// Hörbücher aus allen Bibliotheken von Audiobookshelf.
    private func sucheHoerbuecher(_ text: String) async -> [Hoerbuch] {
        guard let abs = sitzung.hoerbuchClient else { return [] }
        var alle: [Hoerbuch] = []
        for b in (try? await abs.bibliotheken()) ?? [] { alle += (try? await abs.suche(in: b.id, nach: text)) ?? [] }
        return alle
    }
}

struct ErgebnisAnsicht: View {
    let ergebnis: Suchergebnis?
    var hoerbuecher: [Hoerbuch] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let k = ergebnis?.artist, !k.isEmpty { KuenstlerReihe(kuenstler: k) }
                if let a = ergebnis?.album, !a.isEmpty { AlbenReihe(titel: "Alben", alben: a) }
                if let t = ergebnis?.song, !t.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Titel").font(.title2.bold()).padding(.horizontal)
                        TitelListe(titel: t)
                    }
                }
                if !hoerbuecher.isEmpty { HoerbuchReihe(titel: "Hörbücher", hoerbuecher: hoerbuecher) }
            }
            .padding(.vertical)
        }
        .background(Farben.hintergrund)
        .overlay {
            if ergebnis?.istLeer == true, hoerbuecher.isEmpty { ContentUnavailableView.search }
        }
    }
}
