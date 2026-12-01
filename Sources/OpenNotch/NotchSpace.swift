import AppKit

/// Keeps the notch panel on its own always-on-top Space, so it stays put while you swipe
/// between Spaces or switch to full-screen apps, like the menu bar does.
///
/// macOS has no public API for this. Like other notch apps, this uses SkyLight (the window
/// server framework) through `dlsym`. If the calls are missing in a future macOS, nothing
/// breaks: the panel behaves like a normal all-Spaces window. Can be turned off in Settings.
@MainActor
final class NotchSpace {
    static let shared = NotchSpace()

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Spaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias WindowsSpaces = @convention(c) (Int32, CFArray, CFArray) -> Int32

    private var conn: Int32 = 0
    private var space: UInt64 = 0
    private var add: WindowsSpaces?
    private var remove: WindowsSpaces?
    private var attached: Set<Int> = []

    var available: Bool { space != 0 && add != nil }

    private init() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return }
        func sym<T>(_ names: [String], _ type: T.Type) -> T? {
            for n in names { if let p = dlsym(h, n) { return unsafeBitCast(p, to: type) } }
            return nil
        }
        guard let mainConn = sym(["SLSMainConnectionID", "CGSMainConnectionID"], MainConnection.self),
              let create = sym(["SLSSpaceCreate", "CGSSpaceCreate"], SpaceCreate.self),
              let setLevel = sym(["SLSSpaceSetAbsoluteLevel", "CGSSpaceSetAbsoluteLevel"], SpaceSetLevel.self),
              let show = sym(["SLSShowSpaces", "CGSShowSpaces"], Spaces.self),
              let addW = sym(["SLSAddWindowsToSpaces", "CGSAddWindowsToSpaces"], WindowsSpaces.self) else { return }
        conn = mainConn()
        let id = create(conn, 1, nil)
        guard id != 0 else { return }
        _ = setLevel(conn, id, Int32.max)
        _ = show(conn, [NSNumber(value: id)] as CFArray)
        space = id
        add = addW
        remove = sym(["SLSRemoveWindowsFromSpaces", "CGSRemoveWindowsFromSpaces"], WindowsSpaces.self)
    }

    func attach(_ window: NSWindow) {
        guard available, let add, window.windowNumber > 0 else { return }
        _ = add(conn, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: space)] as CFArray)
        attached.insert(window.windowNumber)
    }

    func detach(_ window: NSWindow) {
        guard available, let remove, attached.contains(window.windowNumber) else { return }
        _ = remove(conn, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: space)] as CFArray)
        attached.remove(window.windowNumber)
    }
}
