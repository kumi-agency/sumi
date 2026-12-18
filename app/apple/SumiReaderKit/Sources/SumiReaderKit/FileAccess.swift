import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Tells a file the app may not read from one that is missing.
public enum FileAccess {
    /// Whether reading `url` is refused: by the App Sandbox, because the user
    /// has not given the app access to it, or by its permissions. A file
    /// that does not exist is not refused.
    public static func isDenied(_ url: URL) -> Bool {
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK)
        if descriptor >= 0 {
            close(descriptor)
            return false
        }
        return errno == EPERM || errno == EACCES
    }
}
