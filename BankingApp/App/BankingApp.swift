import SwiftUI

@main
struct BankingApp: App {
    init() {
        AppConfig.current.logSummary()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(AppColor.brand)
                // Chạm ra ngoài ô nhập ở mọi màn (kể cả sheet) thì hạ bàn phím.
                .onAppear { DispatchQueue.main.async { KeyboardDismissal.shared.install() } }
        }
    }
}
