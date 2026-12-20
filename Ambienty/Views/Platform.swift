import SwiftUI

/// Colours and toolbar slots that differ between iOS and macOS. The app is dark only, so the Mac
/// versions are the iOS dark-mode values.
extension Color {
    #if os(iOS)
    static let fillSystem = Color(.systemFill)
    static let fillTertiary = Color(.tertiarySystemFill)
    static let fillQuaternary = Color(.quaternarySystemFill)
    static let separatorLine = Color(.separator)
    static let backgroundBase = Color(.systemBackground)
    static let backgroundSecondary = Color(.secondarySystemBackground)
    /// Sheet background from the design (Backgrounds / Primary – Elevated): the system background
    /// resolves to its elevated shade inside a sheet
    static let sheetBackground = Color(uiColor: UIColor { traits in
        // Elevated even outside a sheet, so the peeking sheet edge on the main screen matches the open sheet
        UIColor.systemBackground.resolvedColor(with: traits.modifyingTraits { $0.userInterfaceLevel = .elevated })
    })
    #else
    private static let fillBase = Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255)
    static let fillSystem = fillBase.opacity(0.36)
    static let fillTertiary = fillBase.opacity(0.24)
    static let fillQuaternary = fillBase.opacity(0.18)
    static let separatorLine = Color(red: 84 / 255, green: 84 / 255, blue: 88 / 255).opacity(0.6)
    static let backgroundBase = Color.black
    static let backgroundSecondary = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let sheetBackground = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    #endif
}

extension ToolbarItemPlacement {
    /// Leading corner of a sheet's bar: where its close button goes
    static var sheetLeading: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .cancellationAction
        #endif
    }

    static var sheetTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }
}
