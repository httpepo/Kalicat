import Foundation

public enum EngineLinks {
    public static func web(_ link: String) -> URL? {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: link), let scheme = url.scheme?.lowercased() {
            return (scheme == "http" || scheme == "https") && url.host() != nil ? url : nil
        }
        guard link.contains("@"), !link.contains(where: \.isWhitespace) else { return nil }
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = link
        return mail.url
    }

    public static let openableExtensions: Set<String> = ["pdf", "docx", "png"]

    public static func canOpen(_ file: URL) -> Bool {
        file.isFileURL && openableExtensions.contains(file.pathExtension.lowercased())
    }
}
