import AppKit
import CoreImage.CIFilterBuiltins

struct WiFiPairingOffer: Equatable {
    let serviceName = "studio-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10).lowercased()
    let password = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()

    var payload: String {
        "WIFI:T:ADB;S:\(serviceName);P:\(password);;"
    }

    func makeImage() -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    static let serviceType = "_adb-tls-pairing._tcp"

    static func endpoints(in output: String, matching instance: (String) -> Bool) -> [String] {
        let endpoints = output.split(separator: "\n").compactMap { line -> String? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            let punctuation = CharacterSet(charactersIn: ".")
            guard fields.count == 3,
                  fields[1].trimmingCharacters(in: punctuation) == serviceType,
                  instance(fields[0].trimmingCharacters(in: punctuation)) else { return nil }
            return String(fields[2])
        }
        return Array(Set(endpoints)).sorted()
    }
}
