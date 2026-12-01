// A touch trace for diagnosing on a device, off unless the app is launched with
// `-traceTouches YES`. It records every touch the window receives (which view
// and gesture recognizers it went to) and what the board did with it, in
// Documents/touches.log, which can be copied off with
// `xcrun devicectl device copy from --domain-type appDataContainer`.
import UIKit

enum TouchTrace {
    /// Launching with `-traceTouches YES` (or NO) also saves the choice, so the trace
    /// keeps running when the app is reopened from the Home Screen.
    static let on: Bool = {
        let on = UserDefaults.standard.bool(forKey: "traceTouches")
        UserDefaults.standard.set(on, forKey: "traceTouches")
        return on
    }()
    private static let start = ProcessInfo.processInfo.systemUptime
    private static let file: FileHandle? = {
        guard on else { return nil }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("touches.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try? FileHandle(forWritingTo: url)
        handle?.seekToEndOfFile()
        handle?.write(Data("---- launch \(Date())\n".utf8))
        return handle
    }()

    static func log(_ line: @autoclosure () -> String) {
        guard let file else { return }
        let t = String(format: "%8.3f ", ProcessInfo.processInfo.systemUptime - start)
        file.write(Data((t + line() + "\n").utf8))
    }

    static func name(_ t: UITouch) -> String { String(UInt(bitPattern: ObjectIdentifier(t).hashValue) % 10000) }
}

final class TraceWindow: UIWindow {
    override func sendEvent(_ event: UIEvent) {
        if TouchTrace.on, event.type == .touches, let touches = event.allTouches {
            for t in touches where t.phase != .stationary && t.phase != .moved {
                let p = t.location(in: self)
                let view = t.view.map { String(describing: type(of: $0)) } ?? "nil"
                let recognizers = (t.gestureRecognizers ?? []).map {
                    "\(type(of: $0))[\($0.state.rawValue)\($0.cancelsTouchesInView ? "c" : "")\($0.delaysTouchesBegan ? "d" : "")]"
                }
                TouchTrace.log("window \(TouchTrace.name(t)) \(t.phase.rawValue) (\(Int(p.x)),\(Int(p.y))) view=\(view) all=\(touches.count) gr=\(recognizers.joined(separator: ","))")
            }
        }
        super.sendEvent(event)
    }
}
