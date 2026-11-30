import CryptoKit
import Foundation

/// Encrypts everything a share sends or takes, as the page itself travels over plain HTTP. The key is in the URL's
/// fragment, which browsers never send, so someone recording the network sees only ciphertext. `context` ties a message
/// to its place, so a recorded one can't be passed off as another.
///
/// It can't protect against someone who changes the page on its way to the phone; only HTTPS could.
nonisolated struct ShareCipher: Sendable {
    let key: SymmetricKey

    init(key: SymmetricKey = SymmetricKey(size: .bits256)) { self.key = key }

    /// The nonce, the ciphertext and the tag, in one.
    func seal(_ data: Data, context: String) throws -> Data {
        try ChaChaPoly.seal(data, using: key, authenticating: Data(context.utf8)).combined
    }

    func open(_ data: Data, context: String) throws -> Data {
        try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data), using: key, authenticating: Data(context.utf8))
    }

    /// What goes in the URL's fragment.
    var fragment: String { key.withUnsafeBytes { Data($0) }.base64URL }

    /// How much longer a sealed message is: the nonce and the tag.
    static let overhead = 12 + 16
}

nonisolated extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
