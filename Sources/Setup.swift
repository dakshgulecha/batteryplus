import SwiftUI

@MainActor
final class Setup: ObservableObject {
    static let shared = Setup()
    static let windowID = NSUserInterfaceItemIdentifier("setup")

    @Published private(set) var iconHidden = false
    @Published private(set) var controlsAllowed = false
    @Published private(set) var waiting = false
    @Published private(set) var declined = false
    private var window: NSWindow?
    private var timer: Timer?
    private var onApproval: (() -> Void)?

    var isComplete: Bool { iconHidden && controlsAllowed }

    func showOnFirstLaunch() {
        guard Monitor.shared.reading != nil else { return }
        if CommandLine.arguments.contains("--setup") { return show() }
        check()
        if !UserDefaults.standard.bool(forKey: "setupShown"), !isComplete { show() }
    }

    func show(onApproval: (() -> Void)? = nil) {
        UserDefaults.standard.set(true, forKey: "setupShown")
        self.onApproval = onApproval
        if !waiting { declined = false }
        check()
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        startChecking()
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        onApproval = nil
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
    }

    func approve() {
        guard !waiting else { return }
        waiting = true
        declined = false
        Task {
            let approved = await Task.detached { Permission.request() }.value
            waiting = false
            declined = !approved
            check()
            if approved {
                onApproval?()
                onApproval = nil
            }
        }
    }

    func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: SetupView(setup: self))
        content.sizingOptions = .preferredContentSize
        let window = SetupWindow(contentViewController: content)
        window.styleMask = .borderless
        window.identifier = Self.windowID
        window.title = "Battery+"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.setContentSize(content.view.fittingSize)
        return window
    }

    private func check() {
        let hidden = OriginalIcon.isHidden, allowed = Permission.isComplete
        if hidden != iconHidden {
            iconHidden = hidden
            // Shows the tick without taking focus away from System Settings.
            if hidden, window?.isVisible == true { window?.orderFrontRegardless() }
        }
        if allowed != controlsAllowed { controlsAllowed = allowed }
    }

    private func startChecking() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }
}

final class SetupWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct SetupView: View {
    @ObservedObject var setup: Setup

    private static let purple = Color(red: 0.64, green: 0.26, blue: 0.71)
    private static let grey = Color(red: 0.67, green: 0.65, blue: 0.73)

    var body: some View {
        VStack(spacing: 0) {
            GlowingBattery(full: setup.isComplete).padding(.bottom, 32)
            Text(setup.isComplete ? "You're all set" : "Welcome to Battery+").font(.system(size: 20, weight: .semibold))
            Text(subtitle).foregroundStyle(Self.grey).padding(.top, 4)
            VStack(spacing: 10) {
                iconStep
                controlsStep
            }
            .padding(.vertical, 20)
            if setup.isComplete {
                button("Done", prominent: true) { setup.close() }.keyboardShortcut(.defaultAction)
            } else {
                button("Finish Later", prominent: false) { setup.close() }
            }
        }
        .background { Button("Close") { setup.close() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .font(.system(size: 13))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(EdgeInsets(top: 40, leading: 24, bottom: 24, trailing: 24))
        .frame(width: 430)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(red: 0.07, green: 0.063, blue: 0.098))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.13)))
    }

    private var subtitle: String {
        if setup.isComplete { return "Click the battery in your menu bar to open Battery+." }
        if setup.iconHidden || setup.controlsAllowed { return "One more thing to set up." }
        return "It's in your menu bar now. Two quick things to set up."
    }

    @ViewBuilder
    private var iconStep: some View {
        if setup.iconHidden {
            finished("Original icon hidden")
        } else {
            step(1, "Hide the original icon", "In Menu Bar settings, turn off Battery so you don't see two.") {
                button("Open Settings", prominent: true) { OriginalIcon.openSettings() }
            }
        }
    }

    @ViewBuilder
    private var controlsStep: some View {
        let lower = ChargeLimit.canGoLower
        if setup.controlsAllowed {
            finished(lower ? "Low Power and charge limits allowed" : "Low Power Mode allowed")
        } else {
            step(2, lower ? "Allow Low Power and charge limits" : "Allow Low Power Mode",
                 setup.declined ? "Not allowed yet. Everything else still works without it."
                     : lower ? "macOS asks for your password once. This only covers those two controls."
                     : "macOS asks for your password once. This only covers turning it on and off.",
                 textColor: setup.declined ? Color(red: 1, green: 0.61, blue: 0.82) : Self.grey) {
                if setup.waiting {
                    ProgressView().controlSize(.small).accessibilityLabel("Waiting for your password")
                } else {
                    button(setup.declined ? "Try Again" : "Allow", prominent: true) { setup.approve() }
                }
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String, textColor: Color = grey,
                      @ViewBuilder action: () -> some View) -> some View {
        row {
            Text("\(number)")
                .foregroundStyle(Color(red: 0.85, green: 0.76, blue: 1))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color(red: 0.2, green: 0.15, blue: 0.31)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(text).foregroundStyle(textColor).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            action()
        }
    }

    private func finished(_ title: String) -> some View {
        row {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Self.purple))
                .accessibilityLabel("Done")
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer(minLength: 0)
        }
    }

    private func row(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12, content: content)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(red: 0.114, green: 0.102, blue: 0.153)))
    }

    private func button(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(SetupButtonStyle(prominent: prominent)).fixedSize()
    }
}

private struct SetupButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(prominent ? Color(red: 0.08, green: 0.075, blue: 0.11) : .white)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(prominent ? .white : Color(red: 0.17, green: 0.16, blue: 0.22)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct GlowingBattery: View {
    let full: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let purple = Color(red: 0.48, green: 0.25, blue: 0.95)
    private let pink = Color(red: 0.95, green: 0.25, blue: 0.66)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        ZStack {
            shape.fill(Color(red: 0.55, green: 0.525, blue: 0.61))
                .shadow(color: purple.opacity(0.7), radius: 16, x: -7)
                .shadow(color: pink.opacity(0.6), radius: 16, x: 7)
            Rectangle().fill(.white)
                .frame(width: full ? 104 : 81)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipShape(shape)
            ZStack {
                RoundedRectangle(cornerRadius: 3).frame(width: 12, height: 38)
                RoundedRectangle(cornerRadius: 3).frame(width: 38, height: 12)
            }
            .foregroundStyle(LinearGradient(colors: [Color(red: 0.6, green: 0.27, blue: 0.78), Color(red: 0.7, green: 0.25, blue: 0.62)],
                                            startPoint: .leading, endPoint: .trailing))
        }
        .frame(width: 104, height: 60)
        .overlay(alignment: .trailing) {
            UnevenRoundedRectangle(bottomTrailingRadius: 5, topTrailingRadius: 5)
                .fill(full ? .white : Color(red: 0.655, green: 0.624, blue: 0.73))
                .frame(width: 5, height: 18)
                .offset(x: 9)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: full)
        .accessibilityHidden(true)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            MenuPlacement.shared.start()
            Setup.shared.showOnFirstLaunch()
        }
    }
}
