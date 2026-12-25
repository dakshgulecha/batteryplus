import Foundation

enum MenuPosition {
    // Near the edge of the screen macOS hangs the menu to the left of its icon. Sliding it over just enough
    // to fit puts it in the same place whatever the icon's width. Only applies right after a click on the menu bar.
    static func x(for menu: NSRect, iconWidth: CGFloat, mouse: NSPoint, screen: NSRect) -> CGFloat {
        let isOnMenuBar = mouse.y > screen.maxY - 40
        let isFlipped = mouse.x > menu.midX && mouse.x <= menu.maxX + 4
        guard isOnMenuBar, isFlipped, iconWidth > 0 else { return menu.minX }
        return max(screen.minX + 8, min(menu.maxX - iconWidth, screen.maxX - menu.width - 8))
    }
}
