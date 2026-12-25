import SwiftUI

// MARK: - Pulsante 3D (in rilievo, si "schiaccia" quando lo premi)

struct ColorButtonStyle: ButtonStyle {
    let color: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 0, y: 1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                ZStack {
                    // bordo inferiore scuro = spessore del pulsante
                    RoundedRectangle(cornerRadius: 10).fill(color.mix(.black, 0.45))
                        .offset(y: pressed ? 1 : 3)
                    // faccia del pulsante
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: [color.mix(.white, 0.25), color, color.mix(.black, 0.15)],
                                             startPoint: .top, endPoint: .bottom))
                    // riflesso in alto
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)],
                                             startPoint: .top, endPoint: .center))
                        .padding(1.5)
                        .mask(RoundedRectangle(cornerRadius: 9).padding(.bottom, 12))
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.05)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
            .offset(y: pressed ? 2 : 0)
            .shadow(color: color.opacity(pressed ? 0.15 : 0.45), radius: pressed ? 2 : 8, y: pressed ? 1 : 5)
            .scaleEffect(pressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressed)
            .saturation(isEnabled ? 1 : 0.2)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

extension Color {
    /// Mescola il colore con un altro (per luci e ombre dei pulsanti)
    func mix(_ other: Color, _ amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.deviceRGB) ?? .gray
        let b = NSColor(other).usingColorSpace(.deviceRGB) ?? .gray
        return Color(red: a.redComponent * (1 - amount) + b.redComponent * amount,
                     green: a.greenComponent * (1 - amount) + b.greenComponent * amount,
                     blue: a.blueComponent * (1 - amount) + b.blueComponent * amount)
    }
}

// MARK: - Buy me a Coffee

/// Pagina Ko-fi di IU6CWS (offerta volontaria).
let kofiURL = URL(string: "https://ko-fi.com/iu6cws")!

/// Pillola gialla "Buy me a Coffee"; se lo spazio non basta resta solo la tazza.
struct CoffeeButton: View {
    @State private var hover = false

    var body: some View {
        Button { NSWorkspace.shared.open(kofiURL) } label: {
            ViewThatFits(in: .horizontal) {
                Text("☕ Buy me a Coffee").fixedSize()
                Text("☕").fixedSize()
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color(red: 1, green: hover ? 0.91 : 0.87, blue: hover ? 0.3 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(L.t("Sostieni lo sviluppo con un caffè su Ko-fi", "Support development with a coffee on Ko-fi"))
        .accessibilityLabel("Buy me a Coffee")
    }
}

// MARK: - Sfondo sfumato

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            LinearGradient(colors: scheme == .dark
                           ? [Color(red: 0.07, green: 0.09, blue: 0.16), Color(red: 0.10, green: 0.07, blue: 0.18)]
                           : [Color(red: 0.90, green: 0.93, blue: 0.99), Color(red: 0.95, green: 0.92, blue: 0.99)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.blue.opacity(scheme == .dark ? 0.25 : 0.15), .clear],
                           center: .topLeading, startRadius: 10, endRadius: 600)
            RadialGradient(colors: [Color.purple.opacity(scheme == .dark ? 0.22 : 0.12), .clear],
                           center: .bottomTrailing, startRadius: 10, endRadius: 650)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Scheda in vetro con profondità

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

extension View {
    func glassCard(radius: CGFloat = 14) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }

    /// Inclinazione 3D che segue il mouse
    func tilt3D(max angle: Double = 8) -> some View { modifier(Tilt3D(maxAngle: angle)) }
}

struct Tilt3D: ViewModifier {
    let maxAngle: Double
    @State private var rx = 0.0
    @State private var ry = 0.0
    @State private var hovering = false

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .frame(width: geo.size.width, height: geo.size.height)
                .rotation3DEffect(.degrees(rx), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(ry), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .scaleEffect(hovering ? 1.02 : 1)
                .shadow(color: .black.opacity(hovering ? 0.45 : 0.3), radius: hovering ? 28 : 18,
                        x: -ry * 1.5, y: 14 + rx * 1.5)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        let nx = (p.x / max(geo.size.width, 1)) - 0.5
                        let ny = (p.y / max(geo.size.height, 1)) - 0.5
                        withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.7)) {
                            ry = nx * maxAngle * 2
                            rx = -ny * maxAngle * 2
                            hovering = true
                        }
                    case .ended:
                        withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { rx = 0; ry = 0; hovering = false }
                    }
                }
        }
    }
}

// MARK: - Indicatore di stato a sfera

struct StatusOrb: View {
    let color: Color
    var size: CGFloat = 14
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [color.mix(.white, 0.55), color, color.mix(.black, 0.45)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.75))
            Circle().fill(.white.opacity(0.7)).frame(width: size * 0.3, height: size * 0.22)
                .offset(x: -size * 0.15, y: -size * 0.2).blur(radius: 0.6)
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.7), radius: 4)
    }
}
