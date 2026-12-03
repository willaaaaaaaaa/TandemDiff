import CoreServices
import Foundation

struct FolderEvent {
    let path: String
    let isOwn: Bool
    let needsFullScan: Bool

    static let fullScan = FolderEvent(path: "", isOwn: false, needsFullScan: true)
}

@MainActor
final class FolderEvents {
    typealias Factory = @MainActor ([String], @escaping @MainActor ([FolderEvent]) -> Void) -> FolderEvents?
    let paths: [String]
    private let stream: FSEventStreamRef
    private final class Handler {
        let changed: @MainActor ([FolderEvent]) -> Void

        init(_ changed: @escaping @MainActor ([FolderEvent]) -> Void) {
            self.changed = changed
        }
    }

    init?(paths: [String], startStream: (FSEventStreamRef) -> Bool = FSEventStreamStart, changed: @escaping @MainActor ([FolderEvent]) -> Void) {
        let handler = Handler(changed)
        defer { withExtendedLifetime(handler) {} }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { raw in
                guard let raw else { return nil }
                _ = Unmanaged<Handler>.fromOpaque(raw).retain()
                return raw
            },
            release: { raw in
                guard let raw else { return }
                Unmanaged<Handler>.fromOpaque(raw).release()
            },
            copyDescription: nil
        )
        guard let stream = FSEventStreamCreate(
            nil,
            { _, raw, count, eventPaths, flags, _ in
                guard let raw else { return }
                let handler = Unmanaged<Handler>.fromOpaque(raw).takeUnretainedValue()
                // The framework frees the event paths after this callback returns.
                guard let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String], paths.count == count else {
                    MainActor.assumeIsolated { handler.changed([.fullScan]) }
                    return
                }
                let own = FSEventStreamEventFlags(kFSEventStreamEventFlagOwnEvent)
                let rescan = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                    | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged)
                let events: [FolderEvent] = (0..<count).map {
                    FolderEvent(path: paths[$0], isOwn: flags[$0] & own != 0, needsFullScan: flags[$0] & rescan != 0)
                }
                MainActor.assumeIsolated { handler.changed(events) }
            },
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.35,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
                | kFSEventStreamCreateFlagMarkSelf)
        ) else { return nil }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard startStream(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
        self.paths = paths
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
