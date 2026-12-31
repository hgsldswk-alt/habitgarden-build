import SwiftUI

struct HabitBadge: View {
    let icon: String

    static let assets: [String: String] = [
        "📚": "badge_book", "💧": "badge_water", "🏃": "badge_runner",
        "🍳": "badge_egg", "🍎": "badge_apple", "🥬": "badge_greens",
        "🌙": "badge_moon", "👀": "badge_eyes", "🦷": "badge_tooth",
        "☀️": "badge_sun", "🫗": "badge_drink", "🌤️": "badge_clouds",
        "📝": "badge_notes", "🎧": "badge_listen", "🖋️": "badge_pen",
        "📒": "badge_notebook", "🎹": "badge_keys", "💻": "badge_laptop",
        "✏️": "badge_pencil", "💬": "badge_talk", "🎓": "badge_cap",
        "🛏️": "badge_bed", "🍲": "badge_pan", "🧾": "badge_receipt",
        "🧹": "badge_broom", "🐕": "badge_dog", "☎️": "badge_phone",
        "🗓️": "badge_calendar", "🧸": "badge_bear", "🧽": "badge_sponge",
        "🚶": "badge_walk", "🙆": "badge_stretch", "🚲": "badge_bike",
        "🧘": "badge_yoga", "🏊": "badge_swim", "🏋️": "badge_weight",
        "👟": "badge_shoe", "🏀": "badge_ball", "🪜": "badge_ladder",
        "🪷": "badge_lotus", "📔": "badge_diary", "🌟": "badge_star",
        "🎵": "badge_music", "📷": "badge_camera", "🌷": "badge_tulip",
        "📵": "badge_mobile", "☕️": "badge_coffee", "🫶": "badge_heart",
        "🪴": "nav_garden", "🍃": "nav_today", "🌱": "nav_today",
        "📖": "badge_book", "✍️": "badge_pen", "🎨": "badge_pencil"
    ]

    var body: some View {
        if let name = Self.assets[icon] {
            GardenImage(name).scaledToFit()
                .shadow(color: .black.opacity(0.18), radius: 1, x: 0.8, y: 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: icon))
        } else {
            Text(verbatim: icon)
                .font(.title2)
                .lineLimit(1).minimumScaleFactor(0.45)
        }
    }
}
