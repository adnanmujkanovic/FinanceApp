import Foundation
import UIKit

/// Photos of documents live in a private Supabase Storage bucket, under <household id>/<document id>.jpg.
/// Row-level policies let only members of the household read or write them.
@MainActor
enum DocumentPhotos {
    private static var cache: [UUID: UIImage] = [:]

    /// Shrinks to at most 1600 px on the long side and compresses, so a phone photo is a few hundred KB.
    static func compressed(_ image: UIImage) -> Data? {
        let longSide = max(image.size.width, image.size.height)
        let scale = longSide > 1600 ? 1600 / longSide : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.7)
    }

    static func upload(_ image: UIImage, documentID: UUID, auth: AuthService) async throws {
        guard let hid = auth.householdID, let data = compressed(image) else {
            throw APIError(status: 0, message: "Could not prepare the photo")
        }
        let token = try await auth.validAccessToken()
        _ = try await SupabaseAPI.send(
            "POST", path: "storage/v1/object/documents/\(hid.uuidString.lowercased())/\(documentID.uuidString.lowercased()).jpg",
            body: data, token: token,
            headers: ["Content-Type": "image/jpeg", "x-upsert": "true"]
        )
        cache[documentID] = image
    }

    static func download(documentID: UUID, auth: AuthService) async -> UIImage? {
        if let hit = cache[documentID] { return hit }
        guard let hid = auth.householdID, let token = try? await auth.validAccessToken(),
              let data = try? await SupabaseAPI.send(
                "GET", path: "storage/v1/object/authenticated/documents/\(hid.uuidString.lowercased())/\(documentID.uuidString.lowercased()).jpg",
                token: token),
              let image = UIImage(data: data)
        else { return nil }
        cache[documentID] = image
        return image
    }
}
