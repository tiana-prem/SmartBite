import UIKit

@MainActor
struct ingredientIdentify {
    let social: SocialStore
    func analyzeObject(images: [IdentifiableImage]) async throws -> [String] {
        guard (1...3).contains(images.count) else { throw ProviderError.message("Choose one to three photos per scan.") }
        var encoded: [String] = []
        for item in images {
            try Task.checkCancellation()
            let image = item.image
            let scale = min(1024 / max(image.size.width, image.size.height), 1)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            guard let jpeg = resized.jpegData(compressionQuality: 0.7), jpeg.count <= 1_000_000 else {
                throw ProviderError.message("This photo is too large. Try a smaller photo.")
            }
            encoded.append(jpeg.base64EncodedString())
        }
        let data = try await social.hostedRequest(["operation": "scan", "images": encoded])
        struct Result: Decodable { let ingredients: [String] }
        return try JSONDecoder().decode(Result.self, from: data).ingredients
    }
}
