import Foundation
import Vision

enum ImageText {
    static func recognize(in bytes: Data) async throws -> String {
        var request = RecognizeTextRequest()
        request.automaticallyDetectsLanguage = true
        let observations = try await request.perform(on: bytes)
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

extension Payload {
    var imageData: Data? {
        guard let item = items.first else { return nil }
        return item["public.png"] ?? item["public.jpeg"] ?? item["public.tiff"]
    }
}
