import SwiftUI
import UIKit

// T-X3 动态字体：原型给的是固定字号，这里按系统文字大小等比缩放。
// 默认档（.large）下等于原型数值，所以基线对比不受影响。

/// 当前系统文字大小。Font.v3 在视图 body 里读取它，文字大小变化时相关视图会自动重绘。
@MainActor
@Observable
final class V3TypeScale {
    static let shared = V3TypeScale()
    var size: DynamicTypeSize = .large

    func scaled(_ value: CGFloat, upTo limit: DynamicTypeSize) -> CGFloat {
        let effective = min(size, limit)
        guard effective != .large else { return value }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(effective))
        return UIFontMetrics(forTextStyle: .body).scaledValue(for: value, compatibleWith: traits)
    }
}

extension Font {
    /// 随动态字体缩放的系统字体。`upTo` 用于地图节点、Dock 等空间固定的控件（另配系统「大内容查看器」）
    @MainActor
    static func v3(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
                   upTo limit: DynamicTypeSize = .accessibility5) -> Font {
        .system(size: V3TypeScale.shared.scaled(size, upTo: limit), weight: weight, design: design)
    }
}

/// 根视图上同步系统文字大小
struct TracksTypeSize: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View {
        content
            .onAppear { V3TypeScale.shared.size = size }
            .onChange(of: size) { _, s in V3TypeScale.shared.size = s }
    }
}
