import SwiftUI
import UIKit

@MainActor struct TutorView: View {
    @EnvironmentObject private var sync: VesselSyncClient
    @EnvironmentObject private var nav: VesselNavigation
    @Environment(\.openURL) private var openURL
    @StateObject private var api = TutorAPIClient()
    @State private var passcode = ""
    @State private var toastText: String?

    private var activeStudents: [TutorStudentDTO] {
        api.students.sorted { a, b in
            let aBadge = a.classDayBadge()
            let bBadge = b.classDayBadge()
            let aRank = aBadge?.isToday == true ? 0 : (aBadge != nil ? 1 : (a.status == "active" ? 2 : 3))
            let bRank = bBadge?.isToday == true ? 0 : (bBadge != nil ? 1 : (b.status == "active" ? 2 : 3))
            if aRank != bRank { return aRank < bRank }
            return a.name < b.name
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar

                if sync.config.tutorPage == nil && api.students.isEmpty {
                    offlineCard
                } else if api.needsPasscode {
                    passcodeUnlockCard
                } else if api.loading && api.students.isEmpty {
                    loadingCard
                } else if let err = api.errorMessage, api.students.isEmpty {
                    errorCard(err)
                } else {
                    if api.isUsingOfflineCache || sync.config.tutorPage == nil {
                        offlineCacheBanner
                    } else if let err = api.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(VesselTheme.apricot)
                            Text(err).font(.caption).foregroundStyle(VesselTheme.apricot)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .vesselCard(padding: 12)
                    }

                    if !api.radarItems.isEmpty {
                        radarStrip
                    }

                    quickPhrasesStrip

                    if activeStudents.isEmpty {
                        VStack(spacing: 10) {
                            Text("暂未读取到学生档案")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(VesselTheme.muted)
                            Button("重新拉取") { Task { await api.refreshOverview() } }
                                .buttonStyle(DuskButton(primary: true))
                        }
                        .frame(maxWidth: .infinity)
                        .vesselCard()
                    } else {
                        sectionHeader("授课学生", count: activeStudents.count)
                        ForEach(activeStudents) { student in
                            NavigationLink {
                                TutorStudentDetailView(student: student, api: api)
                            } label: {
                                studentCard(student)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 30)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(DuskBackdrop(accentTint: VesselTheme.mint))
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await sync.synchronize(pullOnly: true)
            api.setTunnelOrigin(sync.config.tutorPage)
            await api.refreshOverview()
        }
        .task(id: sync.config.tutorPage) {
            api.setTunnelOrigin(sync.config.tutorPage)
            if sync.config.tutorPage != nil {
                await api.refreshOverview()
            }
        }
        .overlay(alignment: .top) {
            if let toastText {
                Text(toastText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(VesselTheme.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(VesselTheme.mint, in: Capsule())
                    .shadow(color: VesselTheme.mint.opacity(0.35), radius: 10, y: 4)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TUTOR DESK")
                    .font(.caption2.monospaced().bold())
                    .tracking(2)
                    .foregroundStyle(VesselTheme.mint)
                Text("家教交付台")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundStyle(VesselTheme.butter)
            }
            Spacer()
            connectionPill
            Menu {
                Button {
                    Task { await refreshAll() }
                } label: { Label("刷新隧道与列表", systemImage: "arrow.clockwise") }
                if let url = sync.config.tutorPage {
                    Button { openURL(url) } label: { Label("在 Safari 打开完整工作台", systemImage: "safari") }
                }
                if !api.savedPasscode().isEmpty {
                    Button(role: .destructive) { api.clearPasscode() } label: {
                        Label("清除已存远程口令", systemImage: "key.slash")
                    }
                }
                Button { nav.sheet = .settings } label: { Label("同步与隧道设置", systemImage: "gearshape") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(VesselTheme.ink)
                    .frame(width: 36, height: 36)
                    .background(VesselTheme.card.opacity(0.95), in: Circle())
                    .overlay(Circle().strokeBorder(VesselTheme.hairline, lineWidth: 0.9))
            }
            .accessibilityLabel("更多选项")
        }
    }

    private var connectionPill: some View {
        let dotColor: Color = {
            if api.needsPasscode { return VesselTheme.apricot }
            if api.connectedOrigin != nil { return VesselTheme.mint }
            if api.isUsingOfflineCache && !api.students.isEmpty { return VesselTheme.butter }
            return VesselTheme.muted
        }()
        let label: String = {
            if api.needsPasscode { return "待解锁" }
            if api.loading { return "连接中" }
            if api.connectedOrigin != nil { return "已连电脑" }
            if api.isUsingOfflineCache && !api.students.isEmpty { return "离线快照" }
            return sync.config.tutorPage == nil ? "未连接" : "待刷新"
        }()
        return HStack(spacing: 6) {
            Circle().fill(dotColor).frame(width: 7, height: 7)
            Text(label).font(.caption.weight(.medium))
        }
        .foregroundStyle(VesselTheme.ink.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(VesselTheme.card.opacity(0.9), in: Capsule())
        .overlay(Capsule().strokeBorder(VesselTheme.hairlineSoft, lineWidth: 0.8))
    }

    private var offlineCacheBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "icloud.slash.fill")
                .foregroundStyle(VesselTheme.butter)
            VStack(alignment: .leading, spacing: 2) {
                Text("离线快照模式 · 简报、错词与已缓存课件可随时翻看")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(VesselTheme.butter)
                if let saved = api.lastSyncedAt {
                    Text("上次同步：\(saved.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(VesselTheme.muted)
                }
            }
            Spacer(minLength: 4)
            Button {
                Task { await refreshAll() }
            } label: {
                Text(api.loading ? "连接中" : "重连")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(VesselTheme.canvas)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(VesselTheme.butter, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(api.loading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .vesselCard(accent: VesselTheme.butter, padding: 12)
    }

    // MARK: - States

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "desktopcomputer")
                .font(.title)
                .foregroundStyle(VesselTheme.mint)
            Text("电脑家教隧道未开启")
                .font(.title3.weight(.bold))
                .foregroundStyle(VesselTheme.butter)
            Text("在电脑上双击桌面「Vessel 手机家教隧道」后，点下方刷新即可自动发现最新地址；原生查看简报、预览 PDF、试听 MP3 并一键发微信。当前离线不影响「当前 / 计时 / 容器」使用。")
                .font(.subheadline)
                .foregroundStyle(VesselTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    Task { await refreshAll() }
                } label: {
                    Label("刷新云端地址", systemImage: "arrow.clockwise")
                }
                .buttonStyle(DuskButton(primary: true, accent: VesselTheme.mint, fullWidth: true))

                Button("前往设置") { nav.sheet = .settings }
                    .buttonStyle(DuskButton(fullWidth: true))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .vesselCard(accent: VesselTheme.mint)
    }

    private var passcodeUnlockCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill").foregroundStyle(VesselTheme.butter)
                Text("解锁电脑家教库")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
            }
            Text("已自动发现电脑隧道，输入一次远程访问口令即可原生连接（安全保存在本机钥匙串，下次免输入）。")
                .font(.caption)
                .foregroundStyle(VesselTheme.muted)
            SecureField("输入电脑远程访问口令", text: $passcode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive()
                .padding(12)
                .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(VesselTheme.hairline))
            if let err = api.errorMessage {
                Text(err).font(.caption).foregroundStyle(VesselTheme.apricot)
            }
            Button {
                let code = passcode
                Task {
                    if await api.unlock(passcode: code) {
                        passcode = ""
                        VesselHaptics.shared.play(.check)
                    }
                }
            } label: {
                Label(api.loading ? "正在验证…" : "解锁并连接", systemImage: "checkmark.shield.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(DuskButton(primary: true, accent: VesselTheme.butter, fullWidth: true))
            .disabled(api.loading || passcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .vesselCard(accent: VesselTheme.butter)
    }

    private var loadingCard: some View {
        HStack(spacing: 12) {
            ProgressView().tint(VesselTheme.mint)
            Text("正在连接电脑家教库…")
                .font(.subheadline)
                .foregroundStyle(VesselTheme.muted)
            Spacer()
        }
        .vesselCard()
    }

    private func errorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(VesselTheme.apricot)
                Text("暂时连不上电脑").font(.headline.weight(.bold)).foregroundStyle(VesselTheme.butter)
            }
            Text(message).font(.subheadline).foregroundStyle(VesselTheme.muted)
            HStack(spacing: 10) {
                Button("重试") { Task { await refreshAll() } }
                    .buttonStyle(DuskButton(primary: true, accent: VesselTheme.butter, fullWidth: true))
                Button("设置") { nav.sheet = .settings }
                    .buttonStyle(DuskButton(fullWidth: true))
            }
        }
        .vesselCard(accent: VesselTheme.apricot)
    }

    // MARK: - Native Content

    private var radarStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("今明与本周作战台", count: api.radarItems.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(api.radarItems.prefix(6)) { item in
                        if let matched = api.students.first(where: { $0.id == item.studentId }) {
                            NavigationLink {
                                TutorStudentDetailView(student: matched, api: api)
                            } label: {
                                radarCard(item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func radarCard(_ item: TutorRadarItemDTO) -> some View {
        let isToday = item.dayBadge == "今天"
        let isTomorrow = item.dayBadge == "明天"
        let accent: Color = isToday ? VesselTheme.mint : (isTomorrow ? VesselTheme.butter : VesselTheme.flamingo)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(item.dayBadge)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(isToday || isTomorrow ? VesselTheme.canvas : VesselTheme.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(isToday ? VesselTheme.mint : (isTomorrow ? VesselTheme.butter : VesselTheme.elevated), in: Capsule())
                Text(item.timeLabel.isEmpty ? String(item.date.dropFirst(5)) : item.timeLabel)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(VesselTheme.muted)
                Spacer(minLength: 4)
                if item.stagedInboxCount > 0 {
                    Label("\(item.stagedInboxCount)", systemImage: "tray.full.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(VesselTheme.apricot)
                }
            }
            Text(item.studentName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(VesselTheme.butter)
                .lineLimit(1)
            Text(item.sessionTypeHint)
                .font(.caption2)
                .foregroundStyle(VesselTheme.ink.opacity(0.85))
                .lineLimit(1)
            HStack(spacing: 5) {
                radarStepPill("备课", done: item.hasPreparedLesson)
                radarStepPill("发微信", done: item.deliveryStatus == "sent")
                radarStepPill("消课", done: item.hasLoggedSession)
                radarStepPill("收款", done: item.paymentStatus == "paid")
            }
        }
        .frame(width: 236, alignment: .leading)
        .vesselCard(accent: isToday ? accent : nil, padding: 13)
    }

    private func radarStepPill(_ label: String, done: Bool) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(done ? VesselTheme.mint : VesselTheme.muted)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(done ? VesselTheme.mint.opacity(0.15) : VesselTheme.glassDark.opacity(0.75), in: Capsule())
    }

    private var quickPhrasesStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常用微信话术 · 点按即复制")
                .font(.caption.weight(.semibold))
                .foregroundStyle(VesselTheme.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TutorQuickPhrase.defaults) { phrase in
                        Button {
                            UIPasteboard.general.string = phrase.text
                            VesselHaptics.shared.play(.check)
                            showToast("已复制：\(phrase.label)")
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "doc.on.doc").font(.caption2)
                                Text(phrase.label).font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(VesselTheme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(VesselTheme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(VesselTheme.hairline, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(VesselTheme.flamingo)
            Text("\(count)")
                .font(.caption2.monospacedDigit().bold())
                .foregroundStyle(VesselTheme.butter)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(VesselTheme.elevated, in: Capsule())
            Spacer()
        }
    }

    private func studentCard(_ student: TutorStudentDTO) -> some View {
        let badge = student.classDayBadge()
        let accentColor: Color = badge?.isToday == true ? VesselTheme.mint : (badge != nil ? VesselTheme.apricot : VesselTheme.flamingo)
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 8) {
                Circle().fill(accentColor).frame(width: 8, height: 8)
                Text(student.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
                    .lineLimit(1)
                Spacer()
                if let badge {
                    Text(badge.label)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(badge.isToday ? VesselTheme.canvas : VesselTheme.apricot)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badge.isToday ? VesselTheme.mint : VesselTheme.apricot.opacity(0.16), in: Capsule())
                }
                if let status = student.latestDeliveryStatus {
                    deliveryBadge(status)
                }
            }

            HStack(spacing: 8) {
                Text(student.compactSchedule)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.muted)
                    .lineLimit(1)
                if let due = student.dueErrorCount, due > 0 {
                    Spacer(minLength: 4)
                    Text("待复测 \(due) 错题")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(VesselTheme.apricot)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(VesselTheme.apricot.opacity(0.14), in: Capsule())
                }
            }

            if let latest = student.latestLabel, !latest.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.fill")
                        .font(.caption2)
                        .foregroundStyle(VesselTheme.mint)
                    Text("最新课次：\(latest)")
                        .font(.caption)
                        .foregroundStyle(VesselTheme.ink.opacity(0.88))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(VesselTheme.muted)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(VesselTheme.glassDark.opacity(0.72), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .vesselCard(accent: badge?.isToday == true ? VesselTheme.mint : nil, padding: 15)
    }

    private func deliveryBadge(_ status: String) -> some View {
        let color: Color = status == "sent" ? VesselTheme.mint : (status == "postponed" ? VesselTheme.apricot : VesselTheme.flamingo)
        return Text(TutorAPIClient.deliveryLabel(for: status))
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
    }

    private func refreshAll() async {
        await sync.synchronize(pullOnly: true)
        api.setTunnelOrigin(sync.config.tutorPage)
        await api.refreshOverview()
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { toastText = text }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeIn(duration: 0.2)) { toastText = nil }
        }
    }
}
