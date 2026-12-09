import Foundation

/// Reine Rechnungen rund um die Hörstelle: Restzeit mit Tempo und „nahe am Schluss“.
public enum Restzeit {
    /// Echte Sekunden bis `ende` bei diesem Tempo (nie negativ).
    public static func sekunden(von zeit: Double, bis ende: Double, tempo: Double = 1) -> Double {
        max(ende - zeit, 0) / max(tempo, 0.1)
    }

    /// „42 Min.“ oder „3 Std. 5 Min.“; unter einer halben Minute „unter 1 Min.“.
    public static func text(_ sekunden: Double) -> String {
        let minuten = Int((sekunden / 60).rounded())
        if minuten < 1 { return "unter 1 Min." }
        return minuten >= 60 ? "\(minuten / 60) Std. \(minuten % 60) Min." : "\(minuten) Min."
    }

    /// Bricht eine Datei ab, zählt das nur nahe am Schluss als Ende (manche Dateien sind minimal kürzer als angegeben).
    /// Sonst war es ein Netzabbruch. Ohne bekannte Länge nie.
    public static func amEnde(_ zeit: Double, ende: Double, spielraum: Double = 3) -> Bool {
        ende > 0 && zeit >= ende - spielraum
    }
}
