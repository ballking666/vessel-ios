import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

enum VesselTheme {
    static let canvas = Color(rgb: 0x110E1D)
    static let card = Color(rgb: 0x1B1630)
    static let elevated = Color(rgb: 0x241D3D)
    static let hairline = Color.white.opacity(0.10)
    static let ink = Color(rgb: 0xE2DDF5)
    static let butter = Color(rgb: 0xFFF3B0)
    static let flamingo = Color(rgb: 0xF3A3B8)
    static let mint = Color(rgb: 0x7CE8D8)
    static let apricot = Color(rgb: 0xF7C59F)
    static let muted = Color(rgb: 0x9B92B8)
    static let dusk = LinearGradient(colors: [Color(rgb: 0x271E45), Color(rgb: 0x4D2859), Color(rgb: 0x9B5169)],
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

struct Wordmark: View {
    var body: some View {
        Text("Vessel").font(.system(size: 37, weight: .medium, design: .serif).italic())
            .tracking(-2).foregroundStyle(VesselTheme.butter)
            .accessibilityAddTraits(.isHeader)
    }
}

struct DuskButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .foregroundStyle(primary ? VesselTheme.canvas : VesselTheme.ink)
            .padding(.horizontal, 15).padding(.vertical, 10)
            .background(primary ? VesselTheme.butter : VesselTheme.elevated, in: Capsule())
            .overlay(Capsule().strokeBorder(VesselTheme.hairline))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    func vesselCard() -> some View {
        self.padding(16).background(VesselTheme.card, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(VesselTheme.hairline))
    }
    func vesselList() -> some View { scrollContentBackground(.hidden).background(VesselTheme.canvas) }
}

struct VesselPills: View {
    let choices: [String]
    @Binding var selection: String
    var label: (String) -> String = VesselLabels.name
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(choices, id: \.self) { value in
                    Button(label(value)) { selection = value }
                        .buttonStyle(DuskButton(primary: value == selection))
                        .accessibilityAddTraits(value == selection ? .isSelected : [])
                }
            }
        }
    }
}

struct SyncIndicator: View {
    @EnvironmentObject private var sync: VesselSyncClient
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(sync.status).font(.caption)
        }.foregroundStyle(VesselTheme.ink).accessibilityElement(children: .combine)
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
            Text("还没有容器").font(.title2.bold())
            Text(connected ? "建一个容器，存下第一笔投入。" : "还没连接云端同步，在右上角设置填入地址与令牌即可拉取你的容器")
                .font(.subheadline).foregroundStyle(VesselTheme.muted).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack(alignment: .leading) { actions }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).vesselCard()
    }

    @ViewBuilder private var actions: some View {
        Button("新建本地容器", action: create).buttonStyle(DuskButton(primary: true))
        Button("云端设置", action: settings).buttonStyle(DuskButton())
    }
}
