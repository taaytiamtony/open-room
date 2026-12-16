import SwiftUI

/// Authentic matte FL Studio-inspired dark slate palette.
/// Zero neon glow, zero rainbow gradients, zero blurred liquid glass.
enum OpenRoomTheme {
    // Matte FL Studio slate-grey surfaces
    static let canvasBg = Color(red: 0.145, green: 0.176, blue: 0.204)         // #252D34
    static let glassFill = Color(red: 0.227, green: 0.259, blue: 0.286)        // #3A4249 (panel chrome)
    static let glassFillElevated = Color(red: 0.255, green: 0.290, blue: 0.322)// #414A52 (toolbar & active chrome)
    static let glassFillDark = Color(red: 0.137, green: 0.165, blue: 0.188)    // #232A30 (recessed LCD & wells)

    // FL Studio signature slate-teal arrangement & piano roll grid
    static let gridBg = Color(red: 0.157, green: 0.216, blue: 0.259)           // #283742
    static let gridAlt = Color(red: 0.137, green: 0.188, blue: 0.227)          // #23303A
    static let gridLine = Color(red: 0.098, green: 0.137, blue: 0.169)         // #19232B

    // Channel Rack signature alternating step colors (steel grey & muted terracotta)
    static let stepGroupA = Color(red: 0.333, green: 0.369, blue: 0.400)       // #555E66
    static let stepGroupB = Color(red: 0.427, green: 0.306, blue: 0.314)       // #6D4E50
    static let channelButton = Color(red: 0.322, green: 0.357, blue: 0.388)    // #525B63

    // Crisp 1px hardware borders (no glow, no heavy shadows)
    static let glassBorder = Color(red: 0.118, green: 0.141, blue: 0.161)      // #1E2429
    static let glassBorderBright = Color(red: 0.325, green: 0.369, blue: 0.404)// #535E67
    static let topHighlight = Color.white.opacity(0.06)

    // Restrained, matte studio accents (classic FL Studio orange & green LEDs + muted tones)
    static let amber = Color(red: 0.898, green: 0.584, blue: 0.227)            // #E5953A (FL Orange)
    static let emerald = Color(red: 0.537, green: 0.827, blue: 0.263)          // #89D343 (FL Green LED)
    static let cyan = Color(red: 0.435, green: 0.639, blue: 0.780)             // #6FA3C7 (Muted Steel Blue)
    static let violet = Color(red: 0.486, green: 0.416, blue: 0.600)           // #7C6A99 (Muted Slate Purple)
    static let magenta = Color(red: 0.659, green: 0.353, blue: 0.384)          // #A85A62 (Muted Brick Rose)
    static let crimson = Color(red: 0.788, green: 0.290, blue: 0.290)          // #C94A4A (Matte Record Red)

    // Crisp, readable studio typography hierarchy
    static let textPrimary = Color(red: 0.886, green: 0.906, blue: 0.922)      // #E2E7EB
    static let textSecondary = Color(red: 0.667, green: 0.706, blue: 0.737)    // #AAB4BC
    static let textMuted = Color(red: 0.467, green: 0.510, blue: 0.545)        // #77828B
}
