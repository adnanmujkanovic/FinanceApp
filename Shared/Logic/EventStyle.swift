import SwiftUI

enum EventKind: String, CaseIterable, Identifiable {
    case trip, kids, family, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .trip: "Trip"
        case .kids: "Kids"
        case .family: "Family"
        case .other: "Other"
        }
    }

    var icon: String {
        switch self {
        case .trip: "airplane"
        case .kids: "figure.and.child.holdinghands"
        case .family: "house.fill"
        case .other: "calendar"
        }
    }

    var color: Color {
        switch self {
        case .trip: .blue
        case .kids: .orange
        case .family: .green
        case .other: .gray
        }
    }

    static func from(_ raw: String) -> EventKind { EventKind(rawValue: raw) ?? .other }
}

// MARK: - Icons that say what it is

enum EventStyle {
    /// Pickable icons: (label, SF Symbol). The empty symbol means "choose from the title".
    static let choices: [(label: String, symbol: String)] = [
        ("Auto", ""), ("Volleyball", "figure.volleyball"), ("Singing", "mic.fill"), ("Swimming", "figure.pool.swim"),
        ("Football", "soccerball"), ("Basketball", "figure.basketball"), ("Tennis", "figure.tennis"),
        ("Dance", "figure.dance"), ("Music", "music.note"), ("Art", "paintpalette.fill"), ("School", "book.fill"),
        ("Martial arts", "figure.martial.arts"), ("Training", "dumbbell.fill"), ("Doctor", "cross.case.fill"),
        ("Birthday", "birthday.cake.fill"), ("Trip", "airplane"),
    ]

    private static let keywords: [(words: [String], symbol: String)] = [
        (["odbojk", "volley"], "figure.volleyball"),
        (["pjevan", "singing", "choir", "vokal", "hor "], "mic.fill"),
        (["plivan", "swim", "bazen", "pool"], "figure.pool.swim"),
        (["fudbal", "nogomet", "football", "soccer"], "soccerball"),
        (["košark", "kosark", "basket"], "figure.basketball"),
        (["tenis", "tennis"], "figure.tennis"),
        (["ples", "dance", "balet", "ballet"], "figure.dance"),
        (["muzi", "music", "klavir", "piano", "gitar", "guitar", "violin"], "music.note"),
        (["crtan", "slikan", "paint", "art "], "paintpalette.fill"),
        (["engleski", "english", "škola", "skola", "school", "tutor", "lekcij", "homework"], "book.fill"),
        (["karate", "judo", "taekwondo", "boks", "box"], "figure.martial.arts"),
        (["trening", "training", "gym", "teretana"], "dumbbell.fill"),
        (["doktor", "doctor", "zubar", "dentist", "pregled", "ljekar"], "cross.case.fill"),
        (["rođendan", "rodjendan", "birthday"], "birthday.cake.fill"),
    ]

    /// The picked icon, else one guessed from the title, else the icon of the type.
    static func symbol(title: String, kind: EventKind, picked: String) -> String {
        if !picked.isEmpty { return picked }
        let low = title.lowercased() + " "
        for k in keywords where k.words.contains(where: { low.contains($0) }) { return k.symbol }
        return kind.icon
    }
}
