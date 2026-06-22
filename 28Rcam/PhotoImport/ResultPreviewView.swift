import SwiftUI

/// 直近の加工結果を全画面で大きく確認するプレビュー。
/// 自動保存済みの画像を閲覧するためのビュー(保存操作は持たない)。
struct ResultPreviewView: View {
    let image: UIImage
    let onClose: () -> Void

    @State private var zoom: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(zoom)
                .gesture(magnify)
                .onTapGesture(count: 2) {
                    withAnimation(.easeInOut(duration: 0.2)) { zoom = zoom > 1 ? 1 : 2 }
                }

            VStack {
                topBar
                Spacer()
            }
        }
        .statusBarHidden()
    }

    // MARK: - 上部バー(閉じる/共有)

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.4))
                    .clipShape(Circle())
            }

            Spacer()

            ShareLink(item: Image(uiImage: image), preview: SharePreview("28Rcam", image: Image(uiImage: image))) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.4))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private var magnify: some Gesture {
        MagnificationGesture()
            .onChanged { zoom = max(1, min($0, 4)) }
            .onEnded { _ in
                if zoom < 1.05 { withAnimation { zoom = 1 } }
            }
    }
}
