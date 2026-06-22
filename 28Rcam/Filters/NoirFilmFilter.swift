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

    func apply(to image: CIImage, intensity: Double, coolness: Double = 0) -> CIImage {
        guard intensity > 0.001 else {
            return coolness > 0.001 ? applyCoolness(to: image, coolness: coolness) : image
        }

        var output = image
        if let kernel,
           let filtered = kernel.apply(extent: image.extent,
                                       arguments: [image, Float(intensity)]) {
            output = filtered
        }

        let vignette = CIFilter.vignette()
        vignette.inputImage = output
        vignette.intensity = Float(0.9 * intensity)
        vignette.radius = 2.2
        if let vignetted = vignette.outputImage {
            output = vignetted
        }

        if coolness > 0.001 {
            output = applyCoolness(to: output, coolness: coolness)
        }

        return output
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
