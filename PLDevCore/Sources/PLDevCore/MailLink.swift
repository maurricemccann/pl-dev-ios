import Foundation

/// A mail draft addressed to one person. The address comes from a public form, so it is never allowed to add fields or people.
public enum MailLink {
    public static func url(to email: String, subject: String, body: String) -> URL? {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.split(separator: "@", omittingEmptySubsequences: false).count == 2,
              address.rangeOfCharacter(from: CharacterSet(charactersIn: ",;?&%<> \"\r\n")) == nil else { return nil }
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return c.url
    }
}
