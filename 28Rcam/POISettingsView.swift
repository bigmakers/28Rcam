import SwiftUI

/// 表示設定シート。
/// 焼き込む情報のオン/オフ(地名・座標・日時)と、近くのスポットのジャンル/件数を設定する。
/// @AppStorage のキーは ContentView と共通なので自動同期される。
struct POISettingsView: View {
    @Environment(\.dismiss) private var dismiss

    // 焼き込む情報トグル
    @AppStorage("showPlaceName") private var showPlaceName = false
    @AppStorage("showCoordinates") private var showCoordinates = false
    @AppStorage("showDateTime") private var showDateTime = false

    // 近くのスポット設定
    @AppStorage("poiGenre") private var poiGenreRaw = POIGenre.none.rawValue
    @AppStorage("poiCount") private var poiCount = 3

    // 色温度(ContentView と同一キーで自動同期)
    @AppStorage("coolness") private var coolness = 0.35

    // フィルム強度(コントラスト/グレイン/減光。ContentView と同一キーで自動同期)
    @AppStorage("filmIntensity") private var intensity = 0.8

    // GR風ハイコントラスト白黒(ContentView と同一キー)
    @AppStorage("monochrome") private var monochrome = false

    // コメント書体(ContentView と同一キー)
    @AppStorage("commentFont") private var commentFontRaw = CommentFont.minchoEditorial.rawValue
    private var commentFontBinding: Binding<CommentFont> {
        Binding(get: { CommentFont.resolve(commentFontRaw) },
                set: { commentFontRaw = $0.rawValue })
    }

    /// rawValue 文字列と POIGenre の橋渡し
    private var genreBinding: Binding<POIGenre> {
        Binding(
            get: { POIGenre(rawValue: poiGenreRaw) ?? .none },
            set: { poiGenreRaw = $0.rawValue }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("焼き込む情報") {
                    Toggle("地名", isOn: $showPlaceName)
                    Toggle("座標(GPS)", isOn: $showCoordinates)
                    Toggle("日時", isOn: $showDateTime)
                }

                Section("近くのスポット") {
                    Picker("ジャンル", selection: genreBinding) {
                        ForEach(POIGenre.allCases) { genre in
                            Text(genre.label).tag(genre)
                        }
                    }
                    .pickerStyle(.menu)

                    Stepper("表示件数: \(poiCount)件", value: $poiCount, in: 1...6)
                }

                Section {
                    Text("撮影地点の近くのスポット名と距離が写真に焼き込まれます。ジャンル『なし』で無効になります。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                Section("コメント書体") {
                    Picker("書体", selection: commentFontBinding) {
                        ForEach(CommentFont.allCases) { font in
                            Text(font.label).tag(font)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section("フィルム調") {
                    Toggle("モノクロ(ハイコントラスト白黒)", isOn: $monochrome)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("コントラスト / 強さ")
                            .font(.system(size: 14))
                        HStack {
                            Image(systemName: "circle.lefthalf.filled")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Slider(value: $intensity, in: 0...1)
                            Text(String(format: "%.0f%%", intensity * 100))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("色味") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("色温度(寒色)")
                            .font(.system(size: 14))
                        HStack {
                            Text("標準")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Slider(value: $coolness, in: 0...1)
                                .tint(.cyan)
                            Text("寒色")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("表示設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { Haptics.tick(); dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

#Preview {
    POISettingsView()
}
