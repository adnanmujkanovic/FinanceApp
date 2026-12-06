import Foundation
import UIKit

/// Sends one receipt photo to the `receipt` function and returns what it read.
@MainActor
enum ReceiptScanner {
    struct Result: Decodable {
        let readable: Bool
        let merchant: String?
        let total: Double?
        let currency: String?
        let date: String?
        let summary: String?
    }

    /// The photo is shrunk first: a receipt is readable at about 1,400 pixels on the long side.
    static func read(_ imageData: Data, auth: AuthService) async throws -> Result {
        guard let image = UIImage(data: imageData) else { throw APIError(status: 0, message: "That is not a picture") }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1400 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let small = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = small.jpegData(compressionQuality: 0.7) else { throw APIError(status: 0, message: "Could not prepare the picture") }

        let token = try await auth.validAccessToken()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let body = try JSONSerialization.data(withJSONObject: [
            "image_base64": jpeg.base64EncodedString(), "media_type": "image/jpeg", "today": f.string(from: .now),
        ] as [String: Any])
        let data = try await SupabaseAPI.send("POST", path: "functions/v1/receipt", body: body, token: token)
        return try JSONDecoder().decode(Result.self, from: data)
    }
}
