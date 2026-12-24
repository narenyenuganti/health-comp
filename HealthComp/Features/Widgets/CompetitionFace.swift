import CryptoKit
import ImageIO
import SwiftUI
import WidgetKit

enum CompetitionFaceFiles {
    static let you = "you"
    static let transferKey = "face"
    static let changedKey = "changed"

    static func directory(bundle: Bundle = .main) -> URL? {
        CompetitionWidgetSnapshot.fileURL(bundle: bundle)?
            .deletingLastPathComponent()
            .appendingPathComponent("Faces", isDirectory: true)
    }

    static func id(for profile: UUID) -> String {
        SHA256.hash(data: Data(profile.uuidString.lowercased().utf8))
            .prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func name(_ id: String) -> String { "\(id).jpg" }

    static func isName(_ name: String) -> Bool {
        name.hasSuffix(".jpg") && name.dropLast(4).allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    static func delivery(_ metadata: [String: Any]?) -> (name: String, changed: Date)? {
        guard let name = metadata?[transferKey] as? String, let changed = metadata?[changedKey] as? Date
        else { return nil }
        return (name, changed)
    }

    private static let decoded = NSCache<NSString, UIImage>()

    static func image(_ id: String?, pixels: CGFloat, in directory: URL? = directory()) -> UIImage? {
        guard let id, let url = directory?.appendingPathComponent(name(id)),
              let changed = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        let key = "\(url.path) \(pixels) \(changed.timeIntervalSinceReferenceDate)" as NSString
        if let image = decoded.object(forKey: key) { return image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: pixels,
              ] as CFDictionary)
        else { return nil }
        let picture = UIImage(cgImage: image)
        decoded.setObject(picture, forKey: key)
        return picture
    }
}

extension EnvironmentValues {
    @Entry var faceChanges = 0
}

struct CompetitionFace: View {
    let name: String
    var photoID: String? = nil
    let size: CGFloat
    var isYou = false
    var holdsBelt = false

    @Environment(\.displayScale) private var displayScale
    @Environment(\.faceChanges) private var changes
    @Environment(\.widgetRenderingMode) private var renderingMode

    static func frame(_ size: CGFloat) -> CGFloat { size * 1.16 }

    var body: some View {
        let _ = changes
        ZStack {
            picture
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay { Circle().stroke(Theme.ink.opacity(0.1), lineWidth: 0.5) }
                .privacySensitive(!isYou)
            if isYou {
                Circle()
                    .strokeBorder(Theme.youFill, lineWidth: max(1.5, size * 0.04))
                    .frame(width: Self.frame(size), height: Self.frame(size))
            }
        }
        .frame(width: Self.frame(size), height: Self.frame(size))
        .overlay(alignment: .bottom) {
            if holdsBelt {
                BeltPlate()
                    .frame(width: size * 0.48)
                    .offset(y: size * 0.08)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var picture: some View {
        if let image = CompetitionFaceFiles.image(
            isYou ? CompetitionFaceFiles.you : photoID, pixels: (size * displayScale).rounded(.up)
        ) {
            fullColor(Image(uiImage: image).resizable()).scaledToFill()
        } else {
            (renderingMode == .fullColor ? Theme.control : Color.white.opacity(0.2))
                .overlay {
                    Text(name.prefix(1).uppercased())
                        .font(.system(size: size * 0.44, weight: .bold))
                        .foregroundStyle(isYou ? Theme.youFill : Theme.ink)
                }
        }
    }

    private func fullColor(_ image: Image) -> some View {
        Group {
            #if os(iOS)
            if #available(iOS 18, *) {
                image.widgetAccentedRenderingMode(.fullColor)
            } else {
                image
            }
            #else
            if #available(watchOS 11, *) {
                image.widgetAccentedRenderingMode(.fullColor)
            } else {
                image
            }
            #endif
        }
    }
}

struct CompetitionFaceRow: View {
    let people: [CompetitionWidgetSnapshot.Group.Person]
    let size: CGFloat
    var overlap: CGFloat = 0.38

    var body: some View {
        HStack(spacing: -size * overlap) {
            ForEach(Array(people.enumerated()), id: \.offset) { index, person in
                CompetitionFace(
                    name: person.name, photoID: person.photoID, size: size, isYou: person.isYou
                )
                .clipShape(
                    CutOut(
                        distance: CompetitionFace.frame(size) - size * overlap,
                        radius: index + 1 < people.count ? radius(people[index + 1]) + 1.5 : 0
                    ),
                    style: FillStyle(eoFill: true)
                )
            }
        }
    }

    private func radius(_ person: CompetitionWidgetSnapshot.Group.Person) -> CGFloat {
        (person.isYou ? CompetitionFace.frame(size) : size) / 2
    }

    private struct CutOut: Shape {
        let distance: CGFloat
        let radius: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path(rect)
            let neighbour = CGRect(x: rect.midX + distance, y: rect.midY, width: 0, height: 0)
            path.addEllipse(in: neighbour.insetBy(dx: -radius, dy: -radius))
            return path
        }
    }
}
