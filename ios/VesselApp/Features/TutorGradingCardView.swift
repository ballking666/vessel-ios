import PhotosUI
import SwiftUI
import UIKit

@MainActor struct TutorGradingCardView: View {
    let student: TutorStudentDTO
    @ObservedObject var api: TutorAPIClient
    let onPreviewPDF: (String, String) -> Void
    let onSharePDF: (String) -> Void
    let onToast: (String) -> Void
    let onErrorsCommitted: () -> Void

    @State private var mode = "dictation" // "dictation" | "essay"
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var stagedImages: [TutorUploadFile] = []
    @State private var referenceText = ""
    @State private var promptText = ""
    @State private var grading = false
    @State private var committingErrors = false
    @State private var committedErrors = false
    @State private var result: TutorGradeResponseDTO?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(VesselTheme.flamingo)
                Text("拍照直接批改作业")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
                Spacer()
                if !stagedImages.isEmpty {
                    Text("已选 \(stagedImages.count) 张")
                        .font(.caption2.monospacedDigit().bold())
                        .foregroundStyle(VesselTheme.flamingo)
                }
            }

            DuskSegmentedControl(
                options: [("dictation", "听写核错"), ("essay", "作文精批")],
                selection: $mode
            )

            if mode == "dictation" {
                TextField("听写范围或目标词（如：211-225，留空则用最近课次）", text: $referenceText)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.ink)
                    .padding(10)
                    .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(VesselTheme.hairlineSoft))
            } else {
                TextField("作文题目要求（可选）", text: $promptText, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.ink)
                    .padding(10)
                    .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(VesselTheme.hairlineSoft))
            }

            HStack(spacing: 8) {
                PhotosPicker(selection: $pickedPhotos, maxSelectionCount: 8, matching: .images) {
                    Label(stagedImages.isEmpty ? "选作业照片（1–8张）" : "重选照片（\(stagedImages.count)）", systemImage: "camera.viewfinder")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(VesselTheme.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(VesselTheme.hairline))
                }
                .disabled(grading)

                Button {
                    Task { await runGrade() }
                } label: {
                    HStack(spacing: 6) {
                        if grading { ProgressView().tint(VesselTheme.canvas).scaleEffect(0.8) }
                        else { Image(systemName: "wand.and.stars") }
                        Text(grading ? "批改中…" : "开始批改")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(VesselTheme.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(VesselTheme.flamingo, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(grading || stagedImages.isEmpty)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.apricot)
            }

            if let res = result {
                resultCard(res)
            }
        }
        .vesselCard(accent: VesselTheme.flamingo, padding: 15)
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPhotos(items) }
        }
    }

    @ViewBuilder private func resultCard(_ res: TutorGradeResponseDTO) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !res.effectiveScoreText.isEmpty {
                Text(res.effectiveScoreText)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(VesselTheme.mint)
            }
            if !res.effectiveSummary.isEmpty {
                Text(res.effectiveSummary)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Itemized dictation rows
            let items = res.effectiveItems
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(items.prefix(20)) { row in
                        let statusColor: Color = row.status == "correct" ? VesselTheme.mint : (row.status == "wrong" ? VesselTheme.flamingo : VesselTheme.apricot)
                        let statusLabel = row.status == "correct" ? "对" : (row.status == "wrong" ? "错" : "待核")
                        HStack(alignment: .top, spacing: 8) {
                            Text(statusLabel)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(statusColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(statusColor.opacity(0.16), in: Capsule())
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(row.no). \(row.target)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(VesselTheme.ink)
                                if row.status != "correct" {
                                    Text("学生写：\(row.studentWritten)\(row.note.map { $0.isEmpty ? "" : " · \($0)" } ?? "")")
                                        .font(.caption2)
                                        .foregroundStyle(VesselTheme.muted)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(VesselTheme.glassDark.opacity(0.75), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }

            // Generated essay PDF preview + share
            if let pdf = res.pdf, !pdf.isEmpty {
                HStack(spacing: 8) {
                    Button {
                        onPreviewPDF(pdf, "作文批改与升格单.pdf")
                    } label: {
                        Label("预览作文批改单 PDF", systemImage: "doc.richtext")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DuskButton(primary: true, accent: VesselTheme.butter, fullWidth: true))

                    Button {
                        onSharePDF(pdf)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(VesselTheme.ink)
                            .frame(width: 38, height: 38)
                            .background(VesselTheme.elevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // 1-tap commit suggested errors to error bank
            let errs = res.effectiveSuggestedErrors
            if !errs.isEmpty {
                Button {
                    Task { await commitErrors(errs) }
                } label: {
                    Label(
                        committedErrors ? "已加入待复测错题库（\(errs.count) 条）" :
                            (committingErrors ? "写入中…" : "一键将 \(errs.count) 条错项加入复测库"),
                        systemImage: committedErrors ? "checkmark.circle.fill" : "plus.circle.fill"
                    )
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(DuskButton(primary: !committedErrors, accent: VesselTheme.apricot, fullWidth: true))
                .disabled(committingErrors || committedErrors)
            }

            // Natural WeChat parent feedback draft
            let draft = res.effectiveWechatDraft
            if !draft.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("发家长微信草稿")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(VesselTheme.mint)
                        Spacer()
                        Button("复制发微信") {
                            UIPasteboard.general.string = draft
                            VesselHaptics.shared.play(.check)
                            onToast("已复制家长微信反馈")
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(VesselTheme.canvas)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(VesselTheme.mint, in: Capsule())
                    }
                    Text(draft)
                        .font(.caption)
                        .foregroundStyle(VesselTheme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(VesselTheme.glassDark.opacity(0.85), in: RoundedRectangle(cornerRadius: 11))
            }
        }
        .padding(.top, 4)
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        defer { pickedPhotos = [] }
        var loaded: [TutorUploadFile] = []
        let stamp = Int(Date().timeIntervalSince1970)
        for (idx, item) in items.enumerated() {
            if let raw = try? await item.loadTransferable(type: Data.self) {
                let jpeg = UIImage(data: raw)?.jpegData(compressionQuality: 0.86) ?? raw
                loaded.append(TutorUploadFile(
                    filename: "grade_\(stamp)_\(idx + 1).jpg",
                    mimeType: "image/jpeg",
                    data: jpeg
                ))
            }
        }
        if !loaded.isEmpty {
            stagedImages = loaded
            committedErrors = false
            errorMessage = nil
        }
    }

    private func runGrade() async {
        guard !stagedImages.isEmpty else { return }
        grading = true
        errorMessage = nil
        committedErrors = false
        defer { grading = false }
        do {
            let res = try await api.submitGrade(
                studentId: student.id,
                mode: mode,
                images: stagedImages,
                referenceText: mode == "dictation" ? referenceText : "",
                promptText: mode == "essay" ? promptText : ""
            )
            result = res
            VesselHaptics.shared.play(.deposit)
            onToast(mode == "dictation" ? "听写核对完成" : "作文批改单已生成")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func commitErrors(_ items: [TutorGradeSuggestedErrorDTO]) async {
        committingErrors = true
        defer { committingErrors = false }
        do {
            try await api.addErrorsBatch(studentId: student.id, items: items)
            committedErrors = true
            VesselHaptics.shared.play(.check)
            onToast("已加入 \(items.count) 条到待复测错题本")
            onErrorsCommitted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
