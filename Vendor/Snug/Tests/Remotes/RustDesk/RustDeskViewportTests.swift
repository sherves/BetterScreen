import RemoteRustDesk
import SnugCore
import Testing

@Suite("RustDesk 的画面区域")
struct RustDeskViewportTests {
    @Test("竖拿声明不扣靠核心夹到 2:1：iPhone Air 竖拿适配 RustDesk，比例是 2（放开上限时这条会红，提醒回头重审）")
    func iPhoneAirPortrait() {
        let iPhoneAir = DeviceScreen(width: 1260, height: 2736, points: 420)
        #expect(ScreenFit(device: iPhoneAir, kind: .phone, orientation: .portrait, viewport: RustDeskRemote.viewport).ratio == 2)
    }
}
