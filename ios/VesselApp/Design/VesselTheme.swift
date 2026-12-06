import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

enum VesselTheme {
    static let canvas = Color(rgb: 0x110E1D)
    static let card = Color(rgb: 0x19142B)
    static let cardTop = Color(rgb: 0x1F1936)
    static let elevated = Color(rgb: 0x261F42)
    static let glassDark = Color(rgb: 0x0C0917)
    static let hairline = Color.white.opacity(0.11)
    static let hairlineSoft = Color.white.opacity(0.06)
    static let ink = Color(rgb: 0xE7E2FA)
    static let butter = Color(rgb: 0xFFF3B0)
    static let flamingo = Color(rgb: 0xF3A3B8)
    static let mint = Color(rgb: 0x7CE8D8)
    static let apricot = Color(rgb: 0xF7C59F)
    static let muted = Color(rgb: 0x9B92B8)
    static let dusk = LinearGradient(colors: [Color(rgb: 0x271E45), Color(rgb: 0x4D2859), Color(rgb: 0x9B5169)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    static let cardGradient = LinearGradient(colors: [cardTop, card], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let borderGradient = LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
}

enum VesselAccent: String, CaseIterable {
    case coral, cyan, gold, amber

    var tones: [Color] {
        let rgb: [UInt32]
        switch self {
        case .coral: rgb = [0xF7C59F, 0xF3A3B8, 0x7C325E]
        case .cyan: rgb = [0xA9F7EC, 0x4CC5B8, 0x1B5A6B]
        case .gold: rgb = [0xFFF3B0, 0xF4BE8C, 0x8D5830]
        case .amber: rgb = [0xFFE29A, 0xE79F60, 0x7D3E25]
        }
        return rgb.map(Color.init(rgb:))
    }

    var primary: Color {
        switch self {
        case .coral: return VesselTheme.flamingo
        case .cyan: return VesselTheme.mint
        case .gold: return VesselTheme.butter
        case .amber: return VesselTheme.apricot
        }
    }

    var rimHighlight: Color {
        switch self {
        case .coral: return Color(rgb: 0xFFF6E0)
        case .cyan: return Color(rgb: 0xE8FFFB)
        case .gold: return Color(rgb: 0xFFFBE6)
        case .amber: return Color(rgb: 0xFFF4D6)
        }
    }

    init(tone: String) { self = Self(rawValue: tone) ?? .coral }
}

enum VesselLabels {
    static let modes = ["solo", "ai_assisted", "ai_background"]
    static let categories = ["academic", "tech", "career", "interest"]
    static let archetypes = ["time", "milestone", "open", "pathway"]
    static let statuses = ["active", "paused", "completed", "closed"]
    static let deadlines = ["none", "tbd", "needs_verification", "confirmed"]
    static let intelKinds = ["reference_note", "confirmed_fact", "needs_verification", "historical_snapshot", "expected_uncredited"]
    static func name(_ raw: String) -> String { names[raw] ?? raw }
    private static let names = [
        "solo": "独立投入", "ai_assisted": "AI 辅助", "ai_background": "AI 后台",
        "academic": "学业", "tech": "技术", "career": "职业", "interest": "兴趣", "finance": "财务",
        "time": "时间", "milestone": "里程碑", "open": "开放", "pathway": "路径", "entry": "记录", "money": "金额", "na": "未标注",
        "active": "进行中", "paused": "暂停", "completed": "已完成", "closed": "已关闭",
        "none": "无期限", "tbd": "日期待定", "needs_verification": "待核验", "confirmed": "已确认",
        "coral": "珊瑚", "cyan": "青碧", "gold": "浅金", "amber": "琥珀",
        "confirmed_fact": "已确认", "historical_snapshot": "历史快照", "expected_uncredited": "预期未计入",
        "reference_note": "备注"
    ]
}

/// Authentic Vessel PC Leonida Dusk atmospheric radial wash background.
struct DuskBackdrop: View {
    var accentTint: Color? = nil

    var body: some View {
        ZStack {
            VesselTheme.canvas
            RadialGradient(colors: [Color(rgb: 0x92497E).opacity(0.24), .clear],
                           center: UnitPoint(x: 0.5, y: -0.06), startRadius: 10, endRadius: 380)
            RadialGradient(colors: [(accentTint ?? VesselTheme.flamingo).opacity(accentTint == nil ? 0.11 : 0.16), .clear],
                           center: UnitPoint(x: 0.88, y: 0.14), startRadius: 10, endRadius: 280)
        }
        .ignoresSafeArea()
    }
}

/// Architectural Vessel wordmark matching PC's bold geometric dusk aesthetic.
struct Wordmark: View {
    var body: some View {
        HStack(spacing: 9) {
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(VesselTheme.glassDark)
                    .frame(width: 14, height: 26)
                Capsule()
                    .fill(LinearGradient(colors: [VesselTheme.apricot, VesselTheme.flamingo, VesselTheme.mint],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 10, height: 15)
                    .padding(.bottom, 2)
                Capsule()
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.15)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1.1)
                    .frame(width: 14, height: 26)
            }
            .shadow(color: VesselTheme.flamingo.opacity(0.35), radius: 6, y: 1)
            .accessibilityHidden(true)

            Text("Vessel")
                .font(.system(size: 26, weight: .black, design: .rounded))
                .tracking(-0.6)
                .foregroundStyle(VesselTheme.butter)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct DuskButton: ButtonStyle {
    var primary = false
    var accent: Color = VesselTheme.butter
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(primary ? VesselTheme.canvas : VesselTheme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background {
                if primary {
                    Capsule().fill(accent)
                } else {
                    Capsule().fill(VesselTheme.elevated.opacity(0.9))
                }
            }
            .overlay {
                Capsule().strokeBorder(primary ? .white.opacity(0.28) : VesselTheme.hairline, lineWidth: 0.9)
            }
            .shadow(color: primary ? accent.opacity(0.26) : .clear, radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Custom Leonida Dusk segmented capsule replacing jarring gray UISegmentedControl.
struct DuskSegmentedControl<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option
    var disabled = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, pair in
                let active = selection == pair.0
                Button {
                    guard !disabled else { return }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        selection = pair.0
                    }
                    VesselHaptics.shared.play(.tab)
                } label: {
                    Text(pair.1)
                        .font((options.count >= 5 ? Font.caption : Font.subheadline).weight(active ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(active ? VesselTheme.canvas : VesselTheme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if active {
                                Capsule().fill(VesselTheme.butter)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background(VesselTheme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(VesselTheme.hairline, lineWidth: 0.85))
        .opacity(disabled ? 0.55 : 1)
    }
}

extension View {
    func vesselCard(accent: Color? = nil, padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .background {
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(VesselTheme.cardGradient)
                    if let accent {
                        RadialGradient(colors: [accent.opacity(0.14), .clear],
                                       center: UnitPoint(x: 0.92, y: 0.55), startRadius: 6, endRadius: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(VesselTheme.borderGradient, lineWidth: 0.9)
            }
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
    }

    func vesselList() -> some View {
        scrollContentBackground(.hidden).background(DuskBackdrop())
    }
}

struct VesselPills: View {
    let choices: [String]
    @Binding var selection: String
    var label: (String) -> String = VesselLabels.name

    var body: some View {
        HStack(spacing: 6) {
            ForEach(choices, id: \.self) { value in
                let active = value == selection
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { selection = value }
                    VesselHaptics.shared.play(.tab)
                } label: {
                    Text(label(value))
                        .font(.caption.weight(active ? .bold : .medium))
                        .foregroundStyle(active ? VesselTheme.canvas : VesselTheme.ink.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(active ? VesselTheme.butter : VesselTheme.elevated.opacity(0.75), in: Capsule())
                        .overlay(Capsule().strokeBorder(active ? .clear : VesselTheme.hairlineSoft, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}

struct SyncIndicator: View {
    @EnvironmentObject private var sync: VesselSyncClient

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .shadow(color: color.opacity(0.7), radius: 4)
            Text(sync.status)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(VesselTheme.ink.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(VesselTheme.card.opacity(0.9), in: Capsule())
        .overlay(Capsule().strokeBorder(VesselTheme.hairlineSoft, lineWidth: 0.8))
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        if sync.busy { return VesselTheme.butter }
        if sync.issue != nil { return VesselTheme.apricot }
        return sync.config.lastSyncAt == nil ? VesselTheme.muted : VesselTheme.mint
    }
}

struct EmptyVessels: View {
    let connected: Bool
    let create: () -> Void
    let settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "cylinder.split.1x2").font(.title).foregroundStyle(VesselTheme.mint)
            Text("还没有容器").font(.title2.bold()).foregroundStyle(VesselTheme.butter)
            Text(connected ? "建一个容器，存下第一笔投入。" : "还没连接云端同步，在右上角设置填入地址与令牌即可拉取你的容器")
                .font(.subheadline).foregroundStyle(VesselTheme.muted).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack(alignment: .leading) { actions }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .vesselCard(accent: VesselTheme.mint)
    }

    @ViewBuilder private var actions: some View {
        Button("新建本地容器", action: create).buttonStyle(DuskButton(primary: true))
        Button("云端设置", action: settings).buttonStyle(DuskButton())
    }
}

extension VesselContainer {
    /// Deterministic Stage-first ordering matching PC Vessel:
    /// active non-long-term stage first -> pinned long-term -> remaining stages in stage.sortOrder.
    @MainActor static func orderedForSelection(containers: [VesselContainer], stages: [VesselStage]) -> [VesselContainer] {
        let stageById = Dictionary(uniqueKeysWithValues: stages.filter { $0.deletedAt == nil }.map { ($0.id, $0) })
        let activeStageId = stages.first { $0.deletedAt == nil && $0.id != "long-term" && $0.statusRaw == "active" }?.id
            ?? stages.first { $0.deletedAt == nil && $0.id != "long-term" }?.id

        func rank(_ c: VesselContainer) -> (Int, Int, Int, String) {
            if c.stageId == activeStageId {
                return (0, 0, c.sortOrder, c.title)
            }
            if c.stageId == "long-term" && c.pinnedOnNow {
                return (1, 0, c.sortOrder, c.title)
            }
            let sOrder = stageById[c.stageId]?.sortOrder ?? 999
            return (2, sOrder, c.sortOrder, c.title)
        }

        return containers.filter(\.isVisible).sorted { rank($0) < rank($1) }
    }
}
