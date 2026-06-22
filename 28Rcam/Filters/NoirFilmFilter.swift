import CoreImage
import CoreImage.CIFilterBuiltins

/// Metal で書いた Core Image カーネル(noirFilm)のラッパー。
/// ビネットを重ねて周辺を落とし、黒の沈みを強調する。
final class NoirFilmFilter {
    static let shared = NoirFilmFilter()

    private let kernel: CIColorKernel? = {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? CIColorKernel(functionName: "noirFilm", fromMetalLibraryData: data)
    }()

    func apply(to image: CIImage, intensity: Double, coolness: Double = 0, monochrome: Bool = false) -> CIImage {
        guard intensity > 0.001 else {
            if monochrome { return applyMono(to: image, intensity: 0) }
            return coolness > 0.001 ? applyCoolness(to: image, coolness: coolness) : image
        }

        var output = image
        if let kernel,
           let filtered = kernel.apply(extent: image.extent,
                                       arguments: [image, Float(intensity)]) {
            output = filtered
        }

        // 周辺減光(強化: intensity → radius 縮小で自然なフィルム感)
        let vignette = CIFilter.vignette()
        vignette.inputImage = output
        vignette.intensity = Float(1.1 * intensity)
        vignette.radius = 1.9
        if let vignetted = vignette.outputImage {
            output = vignetted
        }

        // コントラスト強化 + 彩度微減(GR風ラフなフィルム調)
        let cc = CIFilter.colorControls()
        cc.inputImage = output
        cc.contrast = Float(1.0 + 0.18 * intensity)
        cc.saturation = Float(1.0 - 0.08 * intensity)
        cc.brightness = 0
        if let contrasted = cc.outputImage {
            output = contrasted
        }

        // フィルムグレイン (静的ノイズ、overlay 系ブレンドで控えめに合成)
        output = applyGrain(to: output, intensity: intensity)

        // モノクロ(GR風ハイコントラスト白黒)優先。寒色は白黒では無効。
        if monochrome {
            output = applyMono(to: output, intensity: intensity)
        } else if coolness > 0.001 {
            output = applyCoolness(to: output, coolness: coolness)
        }

        return output
    }

    /// GR風ハイコントラスト白黒: 完全脱色 + 追加コントラスト。
    private func applyMono(to image: CIImage, intensity: Double) -> CIImage {
        let cc = CIFilter.colorControls()
        cc.inputImage = image
        cc.saturation = 0
        cc.contrast = Float(1.0 + 0.15 * intensity)   // ハイコントラスト
        cc.brightness = 0
        return cc.outputImage ?? image
    }

    /// フィルムグレインを低不透明度でオーバーレイブレンドする。
    /// extent が有限であること前提(プレビュー/保存とも有限)。
    private func applyGrain(to image: CIImage, intensity: Double) -> CIImage {
        // ランダムノイズを生成してimage.extentにクロップ
        let extent = image.extent
        guard let noise = CIFilter(name: "CIRandomGenerator")?.outputImage?
            .cropped(to: extent) else { return image }

        // モノクロ化(グレイン色付き防止)
        let mono = CIFilter.colorMatrix()
        mono.inputImage = noise
        // RGB を輝度に畳み込んでグレースケールにする
        let grayW = CGFloat(0.299)
        let grayWg = CGFloat(0.587)
        let grayWb = CGFloat(0.114)
        mono.rVector = CIVector(x: grayW, y: grayWg, z: grayWb, w: 0)
        mono.gVector = CIVector(x: grayW, y: grayWg, z: grayWb, w: 0)
        mono.bVector = CIVector(x: grayW, y: grayWg, z: grayWb, w: 0)
        mono.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        mono.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        guard let grayNoise = mono.outputImage?.cropped(to: extent) else { return image }

        // グレインをオーバーレイブレンドで合成(実効 ~10% 相当、不透明度で調整)
        // CISoftLightBlendMode を使用して自然なフィルム感
        let grainStrength = Float(0.10 * intensity)   // 8~10% 程度
        // グレインを中間グレー(0.5)基準にシフトし、強度スケール
        // bias で 0.5→0 シフト、rVector で強度調整
        let scaleMatrix = CIFilter.colorMatrix()
        scaleMatrix.inputImage = grayNoise
        let s = CGFloat(grainStrength * 2)  // [-0.5..+0.5] をスケール
        scaleMatrix.rVector = CIVector(x: s, y: 0, z: 0, w: 0)
        scaleMatrix.gVector = CIVector(x: 0, y: s, z: 0, w: 0)
        scaleMatrix.bVector = CIVector(x: 0, y: 0, z: s, w: 0)
        scaleMatrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        scaleMatrix.biasVector = CIVector(
            x: CGFloat(0.5 - grainStrength),
            y: CGFloat(0.5 - grainStrength),
            z: CGFloat(0.5 - grainStrength),
            w: 0)
        guard let scaledGrain = scaleMatrix.outputImage?.cropped(to: extent) else { return image }

        // SoftLight ブレンドで元画像に重ねる
        let blend = CIFilter(name: "CISoftLightBlendMode")
        blend?.setValue(scaledGrain, forKey: kCIInputImageKey)
        blend?.setValue(image, forKey: kCIInputBackgroundImageKey)
        guard let blended = blend?.outputImage?.cropped(to: extent) else { return image }
        return blended
    }

    /// チャンネルゲイン方式で寒色シフトを適用する。
    /// R を僅かに下げ、B を僅かに上げることで確実に寒色になる。
    private func applyCoolness(to image: CIImage, coolness: Double) -> CIImage {
        let k = Float(max(0, min(coolness, 1)))
        let colorMatrix = CIFilter.colorMatrix()
        colorMatrix.inputImage = image
        colorMatrix.rVector = CIVector(x: CGFloat(1.0 - 0.10 * k), y: 0, z: 0, w: 0)
        colorMatrix.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
        colorMatrix.bVector = CIVector(x: 0, y: 0, z: CGFloat(1.0 + 0.12 * k), w: 0)
        colorMatrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        colorMatrix.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        return colorMatrix.outputImage ?? image
    }
}
