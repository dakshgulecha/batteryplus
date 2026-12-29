import Foundation

enum MenuPosition {
    // Near the edge of the screen macOS hangs the menu to the left of its icon. Sliding it over just enough
    // to fit puts it in the same place whatever the icon's width.
    // Only applies right after a click on the menu bar.
    static func x(for menu: NSRect, icon_width: CGFloat, mouse: NSPoint, screen: NSRect) -> CGFloat {
        let is_on_menu_bar = mouse.y > screen.maxY - 40
        let is_flipped = mouse.x > menu.midX && mouse.x <= menu.maxX + 4
        guard is_on_menu_bar, is_flipped, icon_width > 0 else { return menu.minX }
        return max(screen.minX + 8, min(menu.maxX - icon_width, screen.maxX - menu.width - 8))
    }

    // The menu starts at the icon's left edge, or ends at its right edge when there's no room.
    static func iconLeft(menu: NSRect, icon_width: CGFloat, mouse: NSPoint) -> CGFloat? {
        [menu.minX, menu.maxX - icon_width].first { ($0 - 6...$0 + icon_width + 6).contains(mouse.x) }
    }
}
