import Combine
import SwiftUI
import UIKit

// MyMoney design system
// Concept: "Calm money". One brand gradient, one signature shape (the ring from the app icon),
// semantic colours that mean the same thing everywhere, rounded figures with steady digits.

enum DS {
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 20
        static let xl: CGFloat = 28
    }

    enum Radius {
        static let hero: CGFloat = 32
        static let card: CGFloat = 26
        static let inner: CGFloat = 16
    }

    /// Money coming in, success, "paid".
    static let mint = Theme.adaptive(light: UIColor(red: 0.05, green: 0.62, blue: 0.42, alpha: 1),
                                     dark: UIColor(red: 0.36, green: 0.88, blue: 0.64, alpha: 1))
    /// Savings and goals.
    static let violet = Theme.adaptive(light: UIColor(red: 0.42, green: 0.30, blue: 0.93, alpha: 1),
                                       dark: UIColor(red: 0.66, green: 0.57, blue: 1.0, alpha: 1))
    /// Light mint used on the blue hero cards.
    static let mintOnBrand = Color(red: 0.55, green: 0.98, blue: 0.80)
    static let warning = Color.orange
    static let danger = Color.red

    /// Rounded figures for every amount in the app.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        return .system(size: size, weight: weight, design: .rounded)
    }
}

enum Motion {
    static let snappy = Animation.spring(response: 0.32, dampingFraction: 0.82)
    static let smooth = Animation.spring(response: 0.5, dampingFraction: 0.86)
    static let bouncy = Animation.spring(response: 0.42, dampingFraction: 0.62)
    static let slow = Animation.spring(response: 1.0, dampingFraction: 0.86)
}

// MARK: - Category look

struct CategoryStyle {
    let symbol: String
    let color: Color
}

extension Cat {
    static func style(_ name: String) -> CategoryStyle {
        switch name {
        case "Food": return CategoryStyle(symbol: "fork.knife", color: .orange)
        case "Transport": return CategoryStyle(symbol: "car.fill", color: .blue)
        case "Shopping": return CategoryStyle(symbol: "bag.fill", color: .pink)
        case "Health": return CategoryStyle(symbol: "cross.case.fill", color: .red)
        case "Entertainment": return CategoryStyle(symbol: "popcorn.fill", color: Color(red: 1.0, green: 0.45, blue: 0.33))
        case "Education": return CategoryStyle(symbol: "book.fill", color: .indigo)
        case "Rent & Housing": return CategoryStyle(symbol: "house.fill", color: .brown)
        case "Electricity": return CategoryStyle(symbol: "bolt.fill", color: Color(red: 0.95, green: 0.72, blue: 0.0))
        case "Water & Gas": return CategoryStyle(symbol: "drop.fill", color: .cyan)
        case "Phone & Internet": return CategoryStyle(symbol: "wifi", color: .teal)
        case "Subscriptions": return CategoryStyle(symbol: "play.rectangle.fill", color: .purple)
        case "Insurance": return CategoryStyle(symbol: "shield.lefthalf.filled", color: Color(red: 0.33, green: 0.52, blue: 0.72))
        case "Loans & EMI": return CategoryStyle(symbol: "building.columns.fill", color: .gray)
        case "Credit card": return CategoryStyle(symbol: "creditcard.fill", color: Color(red: 0.25, green: 0.30, blue: 0.42))
        case "Income": return CategoryStyle(symbol: "arrow.down.left", color: DS.mint)
        case "Savings": return CategoryStyle(symbol: "target", color: DS.violet)
        case "Other": return CategoryStyle(symbol: "ellipsis", color: .gray)
        default:
            // Your own categories: a tag icon in a colour that stays the same for that name.
            let palette: [Color] = [.teal, .indigo, .pink, .orange, .cyan, .purple, .green, .blue, .brown]
            let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
            return CategoryStyle(symbol: "tag.fill", color: palette[sum % palette.count])
        }
    }
}

func categoryColor(_ name: String) -> Color {
    return Cat.style(name).color
}

// MARK: - Building blocks

/// Rounded square with a white symbol, like the icons in iOS Settings.
struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

/// Bold heading that sits above a card, with an optional action on the right.
struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.bold))
            Spacer()
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }
}

/// Small coloured capsule: "Today", "Overdue", "Paid", "−12%".
struct Chip: View {
    let text: String
    var color: Color = .secondary
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let symbol = symbol {
                Image(systemName: symbol)
            }
            Text(text)
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.15), in: Capsule())
    }
}

/// The signature ring. Sweeps to its value when it appears and whenever the value changes.
struct RingView: View {
    var progress: Double
    var lineWidth: CGFloat = 12
    var colors: [Color] = [Color.white, DS.mintOnBrand]
    var track: Color = Color.white.opacity(0.2)
    @State private var shown: Double = 0

    private func clamp(_ v: Double) -> Double {
        if v.isNaN || v.isInfinite { return 0 }
        return min(1, max(0, v))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .onAppear {
            withAnimation(Motion.slow.delay(0.15)) { shown = clamp(progress) }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(Motion.smooth) { shown = clamp(newValue) }
        }
    }
}

/// One bar split into coloured parts, for "what kind of bills".
struct StackedBar: View {
    let parts: [CategoryTotal]
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let total = max(parts.reduce(0) { $0 + $1.amount }, 0.0001)
            let gap: CGFloat = 3
            let usable = max(0, geo.size.width - gap * CGFloat(max(parts.count - 1, 0)))
            HStack(spacing: gap) {
                ForEach(parts) { p in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(categoryColor(p.name).gradient)
                        .frame(width: max(4, usable * CGFloat(p.amount / total)) * (shown ? 1 : 0))
                }
            }
        }
        .frame(height: 14)
        .onAppear {
            withAnimation(Motion.slow.delay(0.1)) { shown = true }
        }
    }
}

/// Icon for a row in Settings.
struct SettingsIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        IconTile(symbol: symbol, color: color, size: 29)
    }
}
