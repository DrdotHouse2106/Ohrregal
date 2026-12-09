import Kern
import SwiftUI

/// Hörstatistik: Hörzeit je Woche und Monat, Meistgehörtes, Tage in Folge und der Jahresrückblick.
/// Gezählt wird auf diesem iPhone (siehe `Statistik` im Kern); ein Server ist dafür nicht nötig.
struct StatistikView: View {
    @State private var monatlich = false
    /// Zeitraum der Ranglisten: 0 = dieser Monat, 1 = dieses Jahr, 2 = alles
    @State private var zeitraum = 1
    @State private var loeschen = false

    var body: some View {
        let tage = Statistik.geteilt.tage
        let wochen = Hoerauswertung.wochen(tage), monate = Hoerauswertung.monate(tage)
        let heute = Hoerauswertung.schluessel(Date())
        let summe = Hoerauswertung.summe(tage, anfang: zeitraum == 2 ? "" : String(heute.prefix(zeitraum == 0 ? 7 : 4)))
        let jahre = Set(tage.keys.compactMap { Int($0.prefix(4)) }).sorted(by: >)
        List {
            if tage.isEmpty {
                Section {
                    Text("Noch nichts gezählt. Die Statistik beginnt mit dem, was du ab jetzt auf diesem iPhone hörst.")
                        .foregroundStyle(Farben.textGedaempft)
                }
            } else {
                Section {
                    LabeledContent("Tage in Folge", value: "\(Hoerauswertung.tageInFolge(tage))")
                    LabeledContent("Diese Woche", value: Restzeit.text(wochen.last?.sekunden ?? 0))
                    LabeledContent("Dieser Monat", value: Restzeit.text(monate.last?.sekunden ?? 0))
                    LabeledContent("Insgesamt", value: Restzeit.text(Hoerauswertung.summe(tage).sekunden))
                }
                Section("Hörzeit in Stunden") {
                    Picker("Zeitraum", selection: $monatlich) {
                        Text("Wochen").tag(false)
                        Text("Monate").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Balkenbild(balken: monatlich ? monate : wochen, monatlich: monatlich)
                }
                Section("Jahresrückblick") {
                    ForEach(jahre, id: \.self) { jahr in
                        NavigationLink(value: Ziel.jahresrueckblick(jahr)) { Label("Dein Jahr \(String(jahr))", systemImage: "sparkles") }
                    }
                }
                Section("Meistgehört") {
                    Picker("Zeitraum", selection: $zeitraum) {
                        Text("Monat").tag(0)
                        Text("Jahr").tag(1)
                        Text("Gesamt").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                Rangliste(titel: "Künstler", werte: summe.kuenstler)
                Rangliste(titel: "Hörbücher", werte: summe.hoerbuecher)
                Rangliste(titel: "Reihen", werte: summe.reihen)
                Rangliste(titel: "Podcasts", werte: summe.podcasts)
                Section {
                    Button("Statistik löschen", role: .destructive) { loeschen = true }
                } footer: {
                    Text("Gezählt wird seit dem \(seit(tage)), und nur, was über dieses iPhone läuft (auch im Auto). Die Statistik liegt nur auf diesem iPhone.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Farben.hintergrund)
        .navigationTitle("Hörstatistik")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Hörstatistik löschen?", isPresented: $loeschen, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { Statistik.geteilt.loeschen() }
        } message: {
            Text("Hörzeiten, Ranglisten und Jahresrückblicke fangen danach wieder von vorn an.")
        }
    }

    /// „09.12.2026“ aus dem ältesten Tag („2026-12-09“).
    private func seit(_ tage: [String: Hoertag]) -> String {
        (tage.keys.min() ?? "").split(separator: "-").reversed().joined(separator: ".")
    }
}

/// Jahresrückblick: das Jahr in Zahlen.
struct JahresrueckblickView: View {
    let jahr: Int

    var body: some View {
        let tage = Statistik.geteilt.tage
        let summe = Hoerauswertung.summe(tage, anfang: String(jahr))
        let hoertage = tage.filter { $0.key.hasPrefix(String(jahr)) && $0.value.sekunden >= Hoerauswertung.hoertagAb }.count
        let silvester = Calendar.current.date(from: DateComponents(year: jahr, month: 12, day: 31)) ?? Date()
        let staerkster = Hoerauswertung.monate(tage, bis: silvester).max { $0.sekunden < $1.sekunden }
        List {
            Section {
                VStack(spacing: 6) {
                    Text(Restzeit.text(summe.sekunden)).font(.system(size: 40, weight: .bold)).foregroundStyle(Farben.verlauf)
                    Text("hast du \(String(jahr)) mit Ohrregal gehört.").foregroundStyle(Farben.textGedaempft)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
            Section("In Zahlen") {
                LabeledContent("Hörtage", value: "\(hoertage)")
                LabeledContent("Längste Folge von Tagen", value: "\(Hoerauswertung.laengsteFolge(tage, jahr: jahr))")
                if let staerkster, staerkster.sekunden > 0 {
                    LabeledContent("Stärkster Monat", value: staerkster.beginn.formatted(.dateTime.month(.wide)) + " · " + Restzeit.text(staerkster.sekunden))
                }
                LabeledContent("Musik", value: Restzeit.text(summe.arten["musik"] ?? 0))
                LabeledContent("Hörbücher", value: Restzeit.text(summe.arten["hoerbuch"] ?? 0))
                LabeledContent("Podcasts", value: Restzeit.text(summe.arten["podcast"] ?? 0))
                LabeledContent("Radio", value: Restzeit.text(summe.arten["radio"] ?? 0))
                LabeledContent("Titel ganz gehört", value: "\(summe.titel)")
                LabeledContent("Hörbücher beendet", value: "\(summe.fertig.count)")
            }
            Rangliste(titel: "Deine Künstler", werte: summe.kuenstler, anzahl: 10)
            Rangliste(titel: "Deine Hörbücher", werte: summe.hoerbuecher, anzahl: 10)
            Rangliste(titel: "Deine Reihen", werte: summe.reihen)
            Rangliste(titel: "Deine Podcasts", werte: summe.podcasts)
            if !summe.fertig.isEmpty {
                Section("Zu Ende gehört") {
                    ForEach(summe.fertig, id: \.self) { Text($0) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Farben.hintergrund)
        .navigationTitle("Dein Jahr \(String(jahr))")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Die meistgehörten Namen mit ihrer Hörzeit.
struct Rangliste: View {
    let titel: String
    let werte: [String: Double]
    var anzahl = 5

    var body: some View {
        let liste = Hoerauswertung.meiste(werte, anzahl)
        if !liste.isEmpty {
            Section(titel) {
                ForEach(Array(liste.enumerated()), id: \.offset) { platz, eintrag in
                    HStack {
                        Text("\(platz + 1).").monospacedDigit().foregroundStyle(Farben.textGedaempft)
                        Text(eintrag.name).lineLimit(1)
                        Spacer()
                        Text(Restzeit.text(eintrag.sekunden)).font(.caption.monospacedDigit()).foregroundStyle(Farben.textGedaempft)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Einfaches Balkenbild (ohne Zusatzbibliothek): je Woche oder Monat ein Balken, darüber die Stunden.
struct Balkenbild: View {
    let balken: [Hoerauswertung.Balken]
    let monatlich: Bool

    var body: some View {
        let hoechster = max(balken.map(\.sekunden).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(balken) { b in
                VStack(spacing: 4) {
                    Text(stunden(b.sekunden)).font(.system(size: 9)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    RoundedRectangle(cornerRadius: 4).fill(Farben.verlauf).frame(height: max(CGFloat(b.sekunden / hoechster) * 110, 2))
                    Text(beschriftung(b.beginn)).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(Farben.textGedaempft)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ansage(b))
            }
        }
        .frame(height: 150, alignment: .bottom)
        .padding(.vertical, 4)
    }

    /// „3,5“ Stunden; unter sechs Minuten bleibt das Feld leer.
    private func stunden(_ sekunden: Double) -> String {
        sekunden < 360 ? "" : String(format: "%.1f", sekunden / 3600).replacingOccurrences(of: ".", with: ",")
    }

    private func ansage(_ b: Hoerauswertung.Balken) -> String {
        let wann = monatlich ? b.beginn.formatted(.dateTime.month(.wide).year()) : "Woche ab " + b.beginn.formatted(date: .abbreviated, time: .omitted)
        return wann + ": " + Restzeit.text(b.sekunden)
    }

    private func beschriftung(_ beginn: Date) -> String {
        monatlich ? beginn.formatted(.dateTime.month(.abbreviated)) : beginn.formatted(.dateTime.day().month(.defaultDigits))
    }
}
