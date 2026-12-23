import Foundation
import CryptoKit

/// Assinatura HMAC-SHA256 de `POST /api/measurements` e `POST /api/speedtests`.
/// Texto assinado: METHOD + "\n" + PATH + "\n" + TIMESTAMP (só o caminho, sem query nem host).
/// Igual ao CommunitySpeedTestsApi.sign no Android.
nonisolated enum RequestSigner {
    static func sign(_ request: inout URLRequest, secret: String = APIConfig.appSecret, now: Date = .now) {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path() ?? "/"
        let timestamp = String(Int(now.timeIntervalSince1970))
        request.setValue(timestamp, forHTTPHeaderField: "X-Timestamp")
        request.setValue(signature(method: method, path: path, timestamp: timestamp, secret: secret),
                         forHTTPHeaderField: "X-Signature")
    }

    static func signature(method: String, path: String, timestamp: String, secret: String) -> String {
        let message = "\(method)\n\(path)\n\(timestamp)"
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(secret.utf8)))
        return mac.map { String(format: "%02x", $0) }.joined()
    }
}
