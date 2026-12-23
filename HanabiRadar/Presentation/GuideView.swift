import SwiftUI

/// Three short pages on how a measurement works. Shown once on first launch, before any
/// permission prompt, and reachable later from the home and settings screens.
struct GuideView: View {
    var finishTitle: LocalizedStringKey = "閉じる"
    let onFinish: () -> Void

    @State private var page = 0

    private struct Page {
        let symbol: String
        let tint: Color
        let title: LocalizedStringKey
        let message: LocalizedStringKey
    }

    private let pages = [
        Page(
            symbol: "camera.viewfinder", tint: Theme.ember, title: "花火にカメラを向ける",
            message: "花火が開く場所が画面に入るように iPhone を構え、できるだけ動かさずに待ちます。"
        ),
        Page(
            symbol: "timer", tint: Theme.rose, title: "光と音の差で距離がわかる",
            message: "音は光よりずっと遅く届きます。発光から爆発音までの時間差で、花火までの距離を推定します。"
        ),
        Page(
            symbol: "lock.shield", tint: Theme.sky, title: "カメラ・マイク・位置情報を使います",
            message: "映像と音声は端末内だけで解析し、送信しません。位置の座標は、気温と標高の取得にのみ送信します。"
        ),
    ]

    private var isLastPage: Bool { page == pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index]).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button {
                if isLastPage {
                    onFinish()
                } else {
                    withAnimation { page += 1 }
                }
            } label: {
                if isLastPage {
                    Text(finishTitle)
                } else {
                    Text("次へ")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .accessibilityIdentifier("guide-next")
        }
        .background(NightBackground())
    }

    private func pageView(_ page: Page) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: page.symbol)
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(page.tint)
                    .frame(height: 150)
                    .accessibilityHidden(true)
                Text(page.title)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(page.message)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
            .padding(.top, 56)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity)
        }
    }
}

#Preview {
    GuideView {}
        .preferredColorScheme(.dark)
}
