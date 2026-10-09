#if DEBUG
import NotchestraCore
import SwiftUI

/// Debug only: every token and component of docs/design/MASTER.md on one screen, for the Fase 3.4
/// snapshots (`scripts/snapshots.sh docs/screens/fase-3-4 "" fase-3-4`).
struct ComponentGallery: View {
    static let size = CGSize(width: 1280, height: 880)

    /// A custom `color` from agents.json, to show that any hex gets its light text.
    private let custom = AgentChannel(hex: 0xD94FA8)
    private let channels: [(String, AgentChannel)] = [
        ("Kiro", .kiro), ("Claude", .claude), ("Gemini", .gemini), ("Codex", .codex),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                SilkLabel("Notchestra · sistema visual")
                Text("Tokens e componentes")
                    .font(Theme.titleFont)
                    .tracking(Theme.titleTracking)
                    .foregroundStyle(Theme.textPrimary)
            }
            HStack(alignment: .top, spacing: Theme.Spacing.panelGap) {
                VStack(spacing: Theme.Spacing.panelGap) {
                    surfaces
                    states
                    type
                }
                .frame(width: 400)
                VStack(spacing: Theme.Spacing.panelGap) {
                    channelStrip
                    HStack(alignment: .top, spacing: Theme.Spacing.panelGap) {
                        meters
                        limits
                    }
                    HStack(alignment: .top, spacing: Theme.Spacing.panelGap) {
                        pips
                        panels
                    }
                    motion
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 46)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window)
    }

    // MARK: Colors

    private var surfaces: some View {
        section("Superfícies") {
            let tokens: [(String, Color)] = [
                ("terminal", Theme.terminal), ("window", Theme.window), ("list", Theme.list),
                ("sidebar", Theme.sidebar), ("panel", Theme.panel), ("control", Theme.control),
            ]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                ForEach(tokens, id: \.0) { name, color in swatch(name, color) }
            }
            HStack(spacing: 14) {
                ForEach([("primary", Theme.textPrimary), ("secondary", Theme.textSecondary),
                         ("tertiary", Theme.textTertiary), ("label", Theme.textLabel)], id: \.0) { name, color in
                    Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(color)
                }
            }
        }
    }

    private var states: some View {
        section("Acento e estados") {
            HStack(spacing: 8) {
                swatch("accent", Theme.accent)
                swatch("success", Theme.success)
                swatch("danger", Theme.danger)
                swatch("idle", Theme.idle)
            }
            HStack(spacing: 6) {
                StatePill(text: "Executando", color: Theme.accentText, glows: true)
                StatePill(text: "Revisando", color: Theme.channelText(.claude), glows: true)
                StatePill(text: "Aprovado", color: Theme.successText)
            }
            HStack(spacing: 6) {
                StatePill(text: "Reprovado", color: Theme.dangerText)
                StatePill(text: "Cancelada", color: Theme.textTertiary, background: Theme.control)
                StatePill(text: "Na fila", color: Theme.textTertiary, background: Theme.control, dot: false)
            }
            Button {} label: {
                Text("Nova execução").frame(maxWidth: .infinity)
            }
            .buttonStyle(ProminentSidebarButtonStyle())
        }
    }

    private var type: some View {
        section("Tipografia") {
            Text("Título de tela 25 pt").font(Theme.titleFont).tracking(Theme.titleTracking).foregroundStyle(Theme.textPrimary)
            Text("Título de seção 17 pt").font(Theme.sectionFont).foregroundStyle(Theme.textPrimary)
            Text("Corpo em 13 pt com entrelinha 1,5. A revisão volta para quem executou até aprovar.")
                .font(Theme.bodyFont)
                .lineSpacing(Theme.bodyLineSpacing)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                SilkLabel("Rótulo serigrafado")
                SilkLabel("Kiro · exec", color: Theme.channelText(.kiro))
            }
            Text("R2/3 · 04:12 · Sources/A.swift").font(Theme.monoBody).foregroundStyle(Theme.textPrimary)
        }
    }

    // MARK: Hardware

    private var channelStrip: some View {
        section("Canais") {
            HStack(alignment: .top, spacing: 10) {
                ForEach(channels + [("Personalizada", custom)], id: \.0) { name, channel in
                    channelCard(name, channel, active: name == "Claude")
                }
            }
        }
    }

    private func channelCard(_ name: String, _ channel: AgentChannel, active: Bool) -> some View {
        let color = Theme.channel(channel)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                LED(color: color)
                LED(color: color, isOn: false)
            }
            SilkLabel(name, color: Theme.channelText(channel))
            Text(channel.hexString).font(Theme.mono).foregroundStyle(Theme.textTertiary)
            ChannelMeter(reading: MeterReading(level: active ? 0.8 : 0.5), color: color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.card, padding: 12, channel: active ? color : nil)
    }

    private var meters: some View {
        section("Medidor de canal") {
            HStack(alignment: .bottom, spacing: 16) {
                ForEach([0, 0.3, 0.5, 1], id: \.self) { level in
                    VStack(alignment: .leading, spacing: 6) {
                        ChannelMeter(reading: MeterReading(level: level), color: Theme.channel(.kiro))
                        Text("\(Int(level * 100))%").font(Theme.mono).foregroundStyle(Theme.textLabel)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach([0.15, 0.55, 0.9], id: \.self) { level in
                    ChannelMeter(reading: MeterReading(level: level), color: Theme.channel(.gemini), orientation: .horizontal, length: 160, thickness: 3)
                }
            }
            Text("Sobe em 80 ms, desce em 600 ms").font(.system(size: 11.5)).foregroundStyle(Theme.textTertiary)
        }
    }

    private var limits: some View {
        section("Barra de limite") {
            limit("Claude · 5h", 0.62, .claude, "reinicia às 22:00")
            limit("Kiro · créditos", 0.38, .kiro, nil)
            limit("Gemini · dia", 0.12, .gemini, "reinicia amanhã")
            VStack(alignment: .leading, spacing: 5) {
                Text("Codex · semana").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                LimitBar(fraction: 0.92, color: Theme.accent, value: "92%", caption: "perto do limite", valueColor: Theme.accentText)
            }
        }
    }

    private func limit(_ title: String, _ fraction: Double, _ channel: AgentChannel, _ caption: String?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            LimitBar(fraction: fraction, color: Theme.channel(channel), value: "\(Int(fraction * 100))%", caption: caption, height: 3)
        }
    }

    private var pips: some View {
        section("Pips de rodada") {
            VStack(alignment: .leading, spacing: 8) {
                RoundPips(pips: [.rejected, .current, .upcoming])
                RoundPips(pips: [.approved, .upcoming, .upcoming])
                RoundPips(pips: [.rejected, .rejected, .rejected])
            }
            RoundTimelinePips(rounds: [
                .init(number: 1, executor: Theme.channel(.kiro), reviewer: Theme.danger),
                .init(number: 2, executor: Theme.channel(.kiro), reviewer: Theme.channel(.claude), isCurrent: true),
                .init(number: 3, executor: nil, reviewer: nil),
            ])
        }
    }

    private var panels: some View {
        section("Painel") {
            Text("Brilho interno de 1 pt no escuro, sombra de 1 a 2 pt no claro.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .themePanel(radius: Theme.Radius.card, padding: 12, background: Theme.list)
            HStack(spacing: 6) {
                ForEach([("control", Theme.Radius.control), ("card", Theme.Radius.card), ("painel", Theme.Radius.panel)], id: \.0) { name, radius in
                    Text("\(name) \(Int(radius))")
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: 72, height: 34)
                        .background(Theme.control, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                }
            }
        }
    }

    private var motion: some View {
        section("Movimento") {
            HStack(spacing: 18) {
                ForEach(Motion.allCases, id: \.self) { motion in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(motion.rawValue).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        Text(motion == .cascata ? "30 ms entre itens" : String(format: "%.2f · %.2f", motion.spring.response, motion.spring.damping))
                            .font(Theme.mono)
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Spacer(minLength: 0)
                Text("Reduzir movimento: fade de 150 ms").font(.system(size: 11.5)).foregroundStyle(Theme.textTertiary)
            }
        }
    }

    // MARK: Helpers

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SilkLabel(title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private func swatch(_ name: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color)
                .frame(height: 30)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
            Text(name).font(Theme.mono).foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
