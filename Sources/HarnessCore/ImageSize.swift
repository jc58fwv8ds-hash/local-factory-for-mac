import Foundation

/// How big a generated image should be (2026-12-24, GUI parity: the mock offers a size choice beside Images' input
/// field; every image model's command already takes {width}/{height}, so this only had to be wired to the screen).
public enum ImageSize {
    public static let choices = ["1024x1024", "1024x1536", "1536x1024"]
    public static let defaultSize = "1024x1024"
    /// The choice beside the input field.
    public static let settingKey = "harness.imageSize"

    /// The two numbers a command's {width}/{height} take; ("1024", "1024") for anything not of this shape.
    public static func dimensions(of size: String) -> (width: String, height: String) {
        let parts = size.split(separator: "x")
        guard parts.count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil else { return ("1024", "1024") }
        return (String(parts[0]), String(parts[1]))
    }
}
