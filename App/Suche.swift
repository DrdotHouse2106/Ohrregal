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
                // Nichts gefunden? Direkt in Ohrwurm (sonst bei Lidarr) weitersuchen und wünschen.
                if text.count >= 2 && sitzung.dienstDa && (sitzung.ohrwurmDa || sitzung.lidarrDa) {
                    NavigationLink(value: sitzung.ohrwurmDa ? Ziel.ohrwurm(text) : Ziel.musikwuensche(text)) {
                        Label("„\(text)“ fehlt? \(sitzung.ohrwurmDa ? "Musik wünschen" : "Bei Lidarr wünschen")", systemImage: "sparkles")
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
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
