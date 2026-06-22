import AVFoundation
import CoreImage
import CoreLocation
import ImageIO
import UIKit
import UniformTypeIdentifiers

struct CaptureOptions {
    var aspectW: CGFloat = 9
    var aspectH: CGFloat = 16
    var intensity: Double
    var coolness: Double = 0
    var monochrome: Bool = false
    var commentFont: CommentFont = .minchoEditorial
    /// 焼き込み情報ブロックの回転(ラジアン)。端末の向きに合わせる。
    var infoRotation: CGFloat = 0
    var location: CLLocation?
    var placeName: String
    var date: Date
    var mapZoom: Double = 1
    /// 地図表示オン/オフ
    var mapEnabled: Bool = false
    /// 見出し下に焼き込むコメント(空なら描画しない)
    var comment: String = ""
    /// 近くのスポット(display 済みの "名前 120m" 文字列)
    var nearbyPlaces: [String] = []
    /// 地名(コード見出し + 📍行)を焼き込むか
    var showPlaceName: Bool = false
    /// 座標を焼き込むか
    var showCoordinates: Bool = false
    /// 日時を焼き込むか
    var showDateTime: Bool = false
}

/// 撮影した写真にフィルタ・オーバーレイを適用し、
/// EXIF GPS 付きの JPEG データを生成する。
final class PhotoRenderer {
    static let shared = PhotoRenderer()

    private let ciContext: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device)
        }
        return CIContext()
    }()

    func render(photo: AVCapturePhoto, options: CaptureOptions) -> Data? {
        guard let data = photo.fileDataRepresentation(),
              var ciImage = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }

        ciImage = NoirFilmFilter.shared.apply(to: ciImage, intensity: options.intensity, coolness: options.coolness, monochrome: options.monochrome)
        ciImage = ciImage.transformed(by: CGAffineTransform(
            translationX: -ciImage.extent.origin.x,
            y: -ciImage.extent.origin.y))

        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        let filtered = UIImage(cgImage: cgImage)
        return renderUIImage(filtered, options: options)
    }

    /// フォトライブラリから選んだ UIImage に同じ加工を適用する。
    func render(image: UIImage, options: CaptureOptions) -> Data? {
        // 呼び出し側(PhotoLibraryPicker.normalized())で正立済みの前提。
        guard let cgInput = image.cgImage else { return nil }
        var ciImage = CIImage(cgImage: cgInput)

        ciImage = NoirFilmFilter.shared.apply(to: ciImage, intensity: options.intensity, coolness: options.coolness, monochrome: options.monochrome)
        ciImage = ciImage.transformed(by: CGAffineTransform(
            translationX: -ciImage.extent.origin.x,
            y: -ciImage.extent.origin.y))

        guard let cgFiltered = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        let filtered = UIImage(cgImage: cgFiltered)
        return renderUIImage(filtered, options: options)
    }

    /// UIImage に対してオーバーレイ合成 → JPEG エンコードを行う共通本体。
    private func renderUIImage(_ filtered: UIImage, options: CaptureOptions) -> Data? {
        let composed = composeOverlay(filtered, options: options)
        return encodeJPEG(composed, options: options)
    }

    // MARK: - 通常モード: 写真の左上に Passage 風のオーバーレイ

    private func composeOverlay(_ rawImage: UIImage, options: CaptureOptions) -> UIImage {
        // 選択されたアスペクト比(幅:高さ)にセンタークロップする
        let image = centerCrop(rawImage, aspectW: options.aspectW, aspectH: options.aspectH)
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { rctx in
            image.draw(in: CGRect(origin: .zero, size: size))

            // 情報ブロックだけ端末の向きに合わせて回転(写真は無回転)。
            // 回転後も情報が枠内に残るよう、向きごとに起点コーナーへ平行移動してから回転する。
            // 起点コーナーに原点を置き、ローカル座標は常に「左上から下・右へ」伸びる。
            let cg = rctx.cgContext
            cg.saveGState()
            let rot = options.infoRotation
            let s0: CGPoint
            if abs(rot - .pi / 2) < 0.01 {
                s0 = CGPoint(x: size.width, y: 0)          // 右上
            } else if abs(rot + .pi / 2) < 0.01 {
                s0 = CGPoint(x: 0, y: size.height)         // 左下
            } else if abs(abs(rot) - .pi) < 0.01 {
                s0 = CGPoint(x: size.width, y: size.height) // 右下
            } else {
                s0 = .zero                                  // 左上(縦)
            }
            cg.translateBy(x: s0.x, y: s0.y)
            cg.rotate(by: rot)

            let u = size.width / 1000.0
            let pad = 44 * u
            var y = pad

            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.55)
            shadow.shadowBlurRadius = 10 * u
            shadow.shadowOffset = CGSize(width: 0, height: 2 * u)

            func draw(_ text: String, font: UIFont, color: UIColor) {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: color,
                    .shadow: shadow,
                ]
                let attributed = NSAttributedString(string: text, attributes: attributes)
                attributed.draw(at: CGPoint(x: pad, y: y))
                y += attributed.size().height + 8 * u
            }

            // 空港コード風の大見出し(地名の先頭3文字)
            if options.showPlaceName, let code = Self.placeCode(from: options.placeName) {
                draw(code,
                     font: .systemFont(ofSize: 84 * u, weight: .heavy),
                     color: .white)
            }
            if options.showPlaceName && !options.placeName.isEmpty {
                draw("📍 " + options.placeName,
                     font: .systemFont(ofSize: 36 * u, weight: .bold),
                     color: .white)
            }
            if options.showCoordinates, let coordinate = options.location?.coordinate {
                draw(coordinate.displayString,
                     font: .monospacedSystemFont(ofSize: 30 * u, weight: .semibold),
                     color: .white)
            }
            if options.showDateTime {
                draw(Self.displayDateFormatter.string(from: options.date),
                     font: .systemFont(ofSize: 30 * u, weight: .medium),
                     color: UIColor.white.withAlphaComponent(0.92))
            }

            // 近くのスポット(日時の下)
            for place in options.nearbyPlaces {
                draw("・" + place,
                     font: .systemFont(ofSize: 26 * u, weight: .semibold),
                     color: UIColor.white.withAlphaComponent(0.9))
            }

            // 左上情報の下に国境アウトライン地図を焼き込む(オフ時はスキップ)
            if options.mapEnabled, let coordinate = options.location?.coordinate {
                let mapSide = size.width * 0.36
                if let map = MapOutlineRenderer.image(for: coordinate, sidePx: mapSide, zoom: options.mapZoom) {
                    let mapTop = y + 12 * u
                    map.draw(in: CGRect(x: pad, y: mapTop, width: mapSide, height: mapSide))
                    y = mapTop + mapSide   // コメントを地図の下に置く
                }
            }

            // コメント(地図の下)。改行ごとに 1 行ずつ描く(最大 10 行)。
            // 行数が多いほどフォントを縮小(1行=44u 〜 10行=22u)。
            if !options.comment.isEmpty {
                y += 14 * u
                let lines = options.comment.split(separator: "\n", omittingEmptySubsequences: false).prefix(10)
                let n = max(1, lines.count)
                let t = CGFloat(n - 1) / 9.0
                // 設定で選んだ雑誌風書体 + 字間。
                let cSize = (44 - t * 22) * u
                let style = options.commentFont
                let commentFont = style.uiFont(size: cSize)
                let kern = style.trackingRatio * cSize
                for line in lines {
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: commentFont,
                        .foregroundColor: UIColor.white,
                        .shadow: shadow,
                        .kern: kern,
                    ]
                    let a = NSAttributedString(string: String(line), attributes: attrs)
                    a.draw(at: CGPoint(x: pad, y: y))
                    y += a.size().height + 8 * u
                }
            }
            cg.restoreGState()
        }
    }

    /// 地名の先頭要素(市区町村)から英字のみ抜き出し、先頭3文字を大文字化した
    /// 空港コード風の見出し(例: "Setagaya, Tokyo, Japan" → "SET")
    static func placeCode(from placeName: String) -> String? {
        guard let first = placeName.split(separator: ",").first else { return nil }
        let letters = first.filter(\.isLetter)
        guard !letters.isEmpty else { return nil }
        return String(letters.prefix(3)).uppercased()
    }

    /// 指定アスペクト比(aspectW:aspectH = 幅:高さ)に中央クロップする。
    private func centerCrop(_ image: UIImage, aspectW: CGFloat, aspectH: CGFloat) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let targetRatio = aspectW / aspectH          // 幅/高さ
        let currentRatio = width / height
        var cropW = width
        var cropH = height
        if currentRatio > targetRatio {
            // 横が広すぎる → 幅を削る
            cropW = height * targetRatio
        } else {
            // 縦が高すぎる → 高さを削る
            cropH = width / targetRatio
        }
        let rect = CGRect(x: (width - cropW) / 2,
                          y: (height - cropH) / 2,
                          width: cropW, height: cropH)
        guard let cropped = cgImage.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped)
    }

    // MARK: - EXIF GPS 付き JPEG エンコード

    private func encodeJPEG(_ image: UIImage, options: CaptureOptions) -> Data? {
        guard let cgImage = image.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }

        let exifDate = Self.exifDateFormatter.string(from: options.date)
        var properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.92,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: exifDate,
                kCGImagePropertyExifDateTimeDigitized: exifDate,
            ],
        ]
        if let location = options.location {
            properties[kCGImagePropertyGPSDictionary] = gpsDictionary(for: location)
        }

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private func gpsDictionary(for location: CLLocation) -> [CFString: Any] {
        let coordinate = location.coordinate
        var gps: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: abs(coordinate.latitude),
            kCGImagePropertyGPSLatitudeRef: coordinate.latitude >= 0 ? "N" : "S",
            kCGImagePropertyGPSLongitude: abs(coordinate.longitude),
            kCGImagePropertyGPSLongitudeRef: coordinate.longitude >= 0 ? "E" : "W",
            kCGImagePropertyGPSTimeStamp: Self.gpsTimeFormatter.string(from: location.timestamp),
            kCGImagePropertyGPSDateStamp: Self.gpsDateFormatter.string(from: location.timestamp),
        ]
        if location.verticalAccuracy > 0 {
            gps[kCGImagePropertyGPSAltitude] = abs(location.altitude)
            gps[kCGImagePropertyGPSAltitudeRef] = location.altitude >= 0 ? 0 : 1
        }
        return gps
    }

    // MARK: - Formatters

    static let displayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    private static let exifDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter
    }()

    private static let gpsTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    private static let gpsDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()
}
