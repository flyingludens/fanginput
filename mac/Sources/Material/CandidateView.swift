import SwiftUI

/// 候选窗的数据模型：面板算好尺寸/分格后塞进来，SwiftUI 视图只负责画。
@MainActor
final class CandidateModel: ObservableObject {
    @Published var items: [(index: Int, word: String)] = []
    @Published var columns: Int = 6
    @Published var expanded: Bool = false
    @Published var highlighted: Int = 0
    @Published var hasMore: Bool = false
    /// 每格宽度（与 items 对齐）
    @Published var cellWidths: [CGFloat] = []
    /// 序号列宽（"6 " 的宽，含尾空格）
    @Published var numberWidth: CGFloat = 12
    /// 行分块：每行是 item 下标的数组
    @Published var rowSpans: [[Int]] = []
}

/// 候选窗 SwiftUI 视图：一格多列网格，序号小字 + 候选大字，高亮填朱红。
struct CandidateView: View {
    @ObservedObject var model: CandidateModel
    private let rowHeight = FangStyle.Metric.candidateRowHeight
    private let gap: CGFloat = 4

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: model.expanded) {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(Array(model.rowSpans.enumerated()), id: \.offset) { rowIdx, row in
                        HStack(spacing: gap) {
                            ForEach(row, id: \.self) { idx in cell(idx) }
                            if model.hasMore && !model.expanded {
                                Text("…")
                                    .font(.system(size: FangStyle.candidateTextSize))
                                    .foregroundStyle(Theme.onSurfaceVariant)
                            }
                        }
                        .id(rowIdx)
                    }
                }
                .padding(FangStyle.Metric.candidatePadding)
            }
            .onChange(of: model.highlighted) { _, h in
                guard h >= 0, h < model.cellWidths.count else { return }
                if let r = model.rowSpans.firstIndex(where: { $0.contains(h) }) {
                    withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(r, anchor: .center) }
                }
            }
        }
        .background(Theme.surfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: M3.Shape.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: M3.Shape.medium, style: .continuous)
            .stroke(Theme.outlineVariant, lineWidth: 1))
    }

    private func cell(_ idx: Int) -> some View {
        let on = idx == model.highlighted
        let num = idx % max(1, model.columns) + 1
        let word = idx < model.items.count ? model.items[idx].word : ""
        let w = idx < model.cellWidths.count ? model.cellWidths[idx] : 40
        return HStack(spacing: 0) {
            Text("\(num)")
                .font(.system(size: 11))
                .foregroundStyle(on ? Color.white : Theme.onSurfaceVariant)
                .frame(width: model.numberWidth, alignment: .leading)
            Text(word)
                .font(.system(size: FangStyle.candidateTextSize))
                .foregroundStyle(on ? Color.white : Theme.onSurface)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, FangStyle.Metric.candidatePadding)
        .frame(width: w, height: rowHeight, alignment: .leading)
        .background(on ? Theme.accent : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: M3.Shape.extraSmall))
    }
}
