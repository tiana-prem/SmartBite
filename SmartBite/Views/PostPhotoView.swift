import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum PostPhotoError: Error { case unreadable }

enum PostPhotoPreparation {
    nonisolated static func jpeg(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
              ] as CFDictionary) else { throw PostPhotoError.unreadable }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { throw PostPhotoError.unreadable }
        // Re-encode the pixels without copying location or other source metadata.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= 5_242_880 else { throw PostPhotoError.unreadable }
        return output as Data
    }
}

struct PostPhotoView: View {
    @EnvironmentObject var social: SocialStore
    let path: String
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 280).clipped()
                    .accessibilityLabel("Post photo")
            } else {
                VStack(spacing: 12) {
                    if failed {
                        Image(systemName: "photo")
                        Text("Photo couldn’t load").font(.subheadline)
                        Button("Retry") { attempt += 1 }
                    } else { ProgressView() }
                }.frame(maxWidth: .infinity).frame(height: 280).background(BiteStyle.sand)
            }
        }.frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 12))
            .task(id: "\(path)-\(attempt)") {
                failed = false
                do {
                    let data = try await social.postImage(path)
                    try Task.checkCancellation()
                    guard let decoded = UIImage(data: data) else { throw PostPhotoError.unreadable }
                    image = decoded
                } catch is CancellationError { }
                catch { failed = true }
            }
    }
}
