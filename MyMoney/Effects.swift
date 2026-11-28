import Combine
import CoreMotion
import SwiftUI
import UIKit

// Everything that only works on newer iOS versions lives in this file, with a fallback
// for older systems. If Xcode ever reports an error in this file, the line it points to
// can be replaced with its fallback below it.

extension Theme {
    static func adaptive(light: UIColor, dark: UIColor) -> Color {
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let meshA = adaptive(light: UIColor(red: 0.12, green: 0.23, blue: 0.84, alpha: 1),
                               dark: UIColor(red: 0.09, green: 0.14, blue: 0.42, alpha: 1))
    static let meshB = adaptive(light: UIColor(red: 0.40, green: 0.28, blue: 0.94, alpha: 1),
                               dark: UIColor(red: 0.25, green: 0.15, blue: 0.52, alpha: 1))
    static let meshC = adaptive(light: UIColor(red: 0.04, green: 0.53, blue: 0.97, alpha: 1),
                               dark: UIColor(red: 0.04, green: 0.30, blue: 0.56, alpha: 1))
}

extension View {
    /// Liquid Glass capsule on iOS 26 and newer, frosted material before that.
    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }

    /// The tab bar shrinks while you scroll down (iOS 26 and newer).
    @ViewBuilder
    func minimizeTabBarOnScroll() -> some View {
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// Keeps content at a comfortable width on iPad and Mac, centred in the window.
    func readableWidth() -> some View {
        return self.frame(maxWidth: 720).frame(maxWidth: .infinity)
    }

    /// Cards shrink and fade slightly at the top and bottom edges while scrolling.
    func scrollFade() -> some View {
        return self.scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .scaleEffect(phase.isIdentity ? 1 : 0.95)
                .opacity(phase.isIdentity ? 1 : 0.65)
        }
    }
}

/// Slowly moving colour background for the big blue cards.
struct HeroBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if #available(iOS 18.0, *) {
            if reduceMotion {
                MeshHero(t: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    MeshHero(t: context.date.timeIntervalSinceReferenceDate)
                }
            }
        } else {
            LinearGradient(colors: [Theme.meshC, Theme.meshA, Theme.meshB],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

@available(iOS 18.0, *)
struct MeshHero: View {
    let t: Double

    var body: some View {
        let s = Float(sin(t * 0.55)) * 0.14
        let c = Float(cos(t * 0.42)) * 0.14
        let points: [SIMD2<Float>] = [
            SIMD2<Float>(0, 0), SIMD2<Float>(0.5 + s, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, 0.5 + c), SIMD2<Float>(0.5 + c, 0.5 + s), SIMD2<Float>(1, 0.5 - c),
            SIMD2<Float>(0, 1), SIMD2<Float>(0.5 - s, 1), SIMD2<Float>(1, 1)
        ]
        let colors: [Color] = [
            Theme.meshC, Theme.meshA, Theme.meshB,
            Theme.meshA, Theme.meshB, Theme.meshA,
            Theme.meshB, Theme.meshA, Theme.meshC
        ]
        MeshGradient(width: 3, height: 3, points: points, colors: colors)
    }
}

/// The two cloud buttons shown at the top of every screen.
struct SyncButtons: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: BackupManager

    var body: some View {
        let unsaved = sync.folderName != nil && store.lastChange > (sync.lastSyncedAt ?? .distantPast)
        HStack(spacing: 16) {
            Button { sync.saveTapped() } label: {
                Image(systemName: "icloud.and.arrow.up")
                    .symbolEffect(.pulse, isActive: sync.busy)
                    .overlay(alignment: .topTrailing) {
                        if unsaved {
                            Circle().fill(Color.orange)
                                .frame(width: 8, height: 8)
                                .offset(x: 4, y: -3)
                                .transition(.scale)
                        }
                    }
            }
            .accessibilityLabel("Save to iCloud Drive")

            Button { sync.loadTapped() } label: {
                Image(systemName: "icloud.and.arrow.down")
                    .symbolEffect(.bounce, value: sync.remoteIsNewer)
                    .overlay(alignment: .topTrailing) {
                        if sync.remoteIsNewer {
                            Circle().fill(Theme.accent)
                                .frame(width: 8, height: 8)
                                .offset(x: 4, y: -3)
                                .transition(.scale)
                        }
                    }
            }
            .accessibilityLabel("Load newest data from iCloud Drive")
        }
        .disabled(sync.busy)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: unsaved)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: sync.remoteIsNewer)
    }
}

/// Message pill that slides down from the top after saving or loading.
struct ToastOverlay: View {
    @EnvironmentObject var sync: BackupManager
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            if let t = sync.toast {
                HStack(spacing: 10) {
                    Image(systemName: t.icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(t.isError ? Color.red : Theme.accent)
                        .symbolEffect(.bounce, value: t.id)
                    Text(t.text)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    if t.canUndo {
                        Button("Undo") {
                            if t.undoEntry { store.undoLast() } else { sync.undoImport() }
                        }
                            .font(.subheadline.weight(.bold))
                            .padding(.leading, 4)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassCapsule()
                .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                .padding(.horizontal, 20)
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: sync.toast)
    }
}

// MARK: - Motion tilt (cards lean and catch the light as you tilt the phone)


@MainActor
final class MotionTilt: ObservableObject {
    static let shared = MotionTilt()

    /// Both values are smoothed and range from -1 to 1.
    @Published var x: Double = 0
    @Published var y: Double = 0

    private let manager = CMMotionManager()
    private var users = 0
    private var basePitch: Double? = nil
    private var baseRoll: Double? = nil

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        basePitch = nil
        baseRoll = nil
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion = motion else { return }
            let pitch = motion.attitude.pitch
            let roll = motion.attitude.roll
            MainActor.assumeIsolated {
                self?.update(pitch: pitch, roll: roll)
            }
        }
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 {
            manager.stopDeviceMotionUpdates()
            x = 0
            y = 0
        }
    }

    private func update(pitch: Double, roll: Double) {
        if basePitch == nil { basePitch = pitch }
        if baseRoll == nil { baseRoll = roll }
        let targetY = max(-1, min(1, (pitch - (basePitch ?? pitch)) / 0.45))
        let targetX = max(-1, min(1, (roll - (baseRoll ?? roll)) / 0.45))
        x = x * 0.82 + targetX * 0.18
        y = y * 0.82 + targetY * 0.18
    }
}

struct HoloTilt: ViewModifier {
    let cornerRadius: CGFloat
    @StateObject private var motion = MotionTilt.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let mx = reduceMotion ? 0 : motion.x
        let my = reduceMotion ? 0 : motion.y
        content
            .overlay {
                LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.24), Color.white.opacity(0)],
                               startPoint: UnitPoint(x: 0.2 + mx * 0.6, y: 0),
                               endPoint: UnitPoint(x: 0.8 + mx * 0.6, y: 1))
                    .blendMode(.plusLighter)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(my * 5), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(mx * -5), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .onAppear { if !reduceMotion { motion.start() } }
            .onDisappear { if !reduceMotion { motion.stop() } }
    }
}

extension View {
    func holoTilt(cornerRadius: CGFloat) -> some View {
        modifier(HoloTilt(cornerRadius: cornerRadius))
    }

    /// Grows slightly when the scroll view is pulled down past the top.
    func stretchOnPull() -> some View {
        return self.visualEffect { content, proxy in
            let pull = proxy.frame(in: .scrollView).minY
            return content.scaleEffect(pull > 0 ? 1 + pull / 700 : 1, anchor: .bottom)
        }
    }
}

/// Rows shrink a little under your finger and spring back.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Confetti

struct ConfettiParticle {
    let vx: Double
    let vy: Double
    let spin: Double
    let angle: Double
    let width: Double
    let height: Double
    let color: Color
    let delay: Double

    static let palette: [Color] = [
        Color(red: 0.49, green: 0.96, blue: 0.78), Color(red: 0.15, green: 0.27, blue: 0.91),
        Color(red: 0.51, green: 0.31, blue: 1.0), Color(red: 0.08, green: 0.68, blue: 1.0),
        Color(red: 1.0, green: 0.80, blue: 0.25), Color(red: 1.0, green: 0.42, blue: 0.62)
    ]

    static func burst(count: Int) -> [ConfettiParticle] {
        var list: [ConfettiParticle] = []
        for _ in 0..<count {
            let direction = Double.random(in: -Double.pi * 0.95 ... -Double.pi * 0.05)
            let speed = Double.random(in: 420...980)
            list.append(ConfettiParticle(vx: cos(direction) * speed,
                                         vy: sin(direction) * speed,
                                         spin: Double.random(in: -9...9),
                                         angle: Double.random(in: 0...6.28),
                                         width: Double.random(in: 7...12),
                                         height: Double.random(in: 10...18),
                                         color: palette[Int.random(in: 0..<palette.count)],
                                         delay: Double.random(in: 0...0.12)))
        }
        return list
    }
}

/// Full-screen confetti burst. Fires each time `trigger` changes.
struct ConfettiView: View {
    let trigger: Int
    @State private var particles: [ConfettiParticle] = []
    @State private var start = Date.distantPast
    @State private var token = UUID()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: particles.isEmpty)) { timeline in
            Canvas { context, size in
                let elapsed = timeline.date.timeIntervalSince(start)
                if elapsed < 0 || elapsed > 3 { return }
                let originX = size.width / 2
                let originY = size.height * 0.42
                for p in particles {
                    let t = elapsed - p.delay
                    if t < 0 { continue }
                    let x = originX + p.vx * t
                    let y = originY + p.vy * t + 0.5 * 1500 * t * t
                    let alpha = max(0, min(1, (3 - elapsed) / 0.8))
                    var layer = context
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(p.angle + p.spin * t))
                    let rect = CGRect(x: -p.width / 2, y: -p.height / 2, width: p.width, height: p.height)
                    layer.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(p.color.opacity(alpha)))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onChange(of: trigger) { _, _ in
            if reduceMotion { return }
            let mine = UUID()
            token = mine
            particles = ConfettiParticle.burst(count: 110)
            start = Date()
            Task {
                try? await Task.sleep(nanoseconds: 3_200_000_000)
                if token == mine { particles = [] }
            }
        }
    }
}

// MARK: - Launch animation

struct MonogramM: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.55))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

/// The app icon drawing itself: the ring sweeps round, the M is written, then it glows.
struct LaunchSplash: View {
    @State private var ring: CGFloat = 0
    @State private var letter: CGFloat = 0
    @State private var pop = false

    private let mint = Color(red: 0.49, green: 0.96, blue: 0.78)

    var body: some View {
        ZStack {
            HeroBackground()
                .ignoresSafeArea()
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 20)
                Circle()
                    .trim(from: 0, to: ring)
                    .stroke(LinearGradient(colors: [Color.white, mint], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 20, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                MonogramM()
                    .trim(from: 0, to: letter)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 18, lineCap: .round, lineJoin: .round))
                    .frame(width: 62, height: 52)
                Circle()
                    .fill(mint)
                    .frame(width: 26, height: 26)
                    .offset(x: -75)
                    .scaleEffect(pop ? 1 : 0.01)
            }
            .frame(width: 150, height: 150)
            .scaleEffect(pop ? 1 : 0.86)
            .shadow(color: Color.white.opacity(pop ? 0.45 : 0), radius: 24)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.75)) { ring = 0.75 }
            withAnimation(.easeOut(duration: 0.5).delay(0.4)) { letter = 1 }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.75)) { pop = true }
        }
    }
}
