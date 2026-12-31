//
//  SkyAlbumConflictSheet.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの、同じ名前のアルバムの選択（Kiro sky-photo-auto-album タスク15.7・要件8.6・8.7）
//
//  - 確定で、記録にアルバムの ID が無く、同じ名前のアルバムが写真アプリにあったときに、候補の確認の画面が下から出す
//    （12/06 の問2 で利用者が決めた形：1 つずつ並べて選ぶ）
//  - 題（conflictTitle）と説明（conflictMessage・名前入り）の下に、同じ名前のアルバムごとに「名前・N枚」と「今あるアルバムを使う」、
//    最後に「新しいアルバムを作る」。2 つ以上あっても枚数で見分けて選べる。並びは係が返した順のまま（準備が名前で探した順・要件8.7）
//  - 「やめる」のボタンは置かない（文のキーが無い。下へ引いて閉じる＝選ばずに閉じたら何もしない。VoiceOver は 2 本指でなぞる取り消し）
//  - 選んだら呼び手の onChoose に渡すだけ（閉じるのは、ViewModel が一覧を下ろしたとき）
//  - 字の色は OS の色で替わる .primary（下地が OS の既定なので、ライト表示では白っぽい。白の textPrimary だと読めなかった・
//    2026-12-08 の案で利用者が承認した）
//  - 文言は SkyAlbumCopy からだけ読む（画面に日本語を直接書かない）
//  - この画面はテストで流れない（シミュレーターで見る）
//

import SwiftUI

/// 同じ名前のアルバムの選択（タスク15.7・問2）
struct SkyAlbumConflictSheet: View {
    // MARK: - Properties

    /// 同じ名前のアルバムの一覧（係が返した順）
    let albums: [SkyAlbumSummary]
    /// 説明の文に入れるアルバムの名前（確認の画面の albumName）
    let albumName: String
    /// 選んだとき（今あるアルバムを使う＝その ID、新しく作る）
    let onChoose: (SkyAlbumChoice) -> Void

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                // 題と説明
                Text(SkyAlbumCopy.text(.conflictTitle))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(SkyAlbumCopy.text(.conflictMessage, albumName: albumName))
                    .font(.system(size: 15, weight: .regular, design: .rounded))
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                // 同じ名前のアルバムごとに、名前と枚数と「今あるアルバムを使う」
                ForEach(albums, id: \.id) { album in
                    albumRow(album)
                }

                // 最後に「新しいアルバムを作る」
                Button {
                    onChoose(.createNew)
                } label: {
                    Text(SkyAlbumCopy.text(.conflictCreateButton))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding()
        }
        // 半分の高さから出し、引き上げれば全部（iOS 16 から）
        .presentationDetents([.medium, .large])
    }

    // MARK: - Private Views

    /// 1 つのアルバム（写真アプリでの名前と枚数・「今あるアルバムを使う」）
    private func albumRow(_ album: SkyAlbumSummary) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            // 名前と枚数（VoiceOver では 1 つにまとめて読む）
            HStack(alignment: .firstTextBaseline) {
                Text(album.title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer(minLength: DesignTokens.Spacing.md)
                Text(SkyAlbumCopy.text(.photoCount, count: album.photoCount))
                    .font(.system(size: 15, weight: .regular, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundColor(.primary)
            .accessibilityElement(children: .combine)

            Button {
                onChoose(.use(album.id))
            } label: {
                Text(SkyAlbumCopy.text(.conflictUseButton))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}
