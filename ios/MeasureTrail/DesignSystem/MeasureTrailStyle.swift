import SwiftUI
import UIKit

enum MeasureTrailStyle {
    static let ink = adaptiveColor(
        light: UIColor(red: 18 / 255, green: 58 / 255, blue: 112 / 255, alpha: 1),
        dark: UIColor(red: 182 / 255, green: 215 / 255, blue: 1, alpha: 1)
    )
    static let blue = adaptiveColor(
        light: UIColor(red: 40 / 255, green: 120 / 255, blue: 207 / 255, alpha: 1),
        dark: UIColor(red: 100 / 255, green: 174 / 255, blue: 1, alpha: 1)
    )
    static let highlight = adaptiveColor(
        light: UIColor(red: 241 / 255, green: 128 / 255, blue: 92 / 255, alpha: 1),
        dark: UIColor(red: 1, green: 164 / 255, blue: 132 / 255, alpha: 1)
    )
    static let accent = adaptiveColor(
        light: UIColor(red: 18 / 255, green: 58 / 255, blue: 112 / 255, alpha: 1),
        dark: UIColor(red: 100 / 255, green: 174 / 255, blue: 1, alpha: 1)
    )
    static let prominentAction = adaptiveColor(
        light: UIColor(red: 18 / 255, green: 58 / 255, blue: 112 / 255, alpha: 1),
        dark: UIColor(red: 40 / 255, green: 95 / 255, blue: 166 / 255, alpha: 1)
    )

    private static func adaptiveColor(light: UIColor, dark: UIColor) -> Color {
        // 动态解析外观，使图表、图标和控件随系统主题即时切换。
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

extension View {
    func measureTrailNavigationTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    func measureTrailActionSurface() -> some View {
        padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
