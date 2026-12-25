import Foundation
import MotoNavigationCore

enum AppConfiguration {
    /// 高德 Web 服务 Key：App 内直连高德，无需自建 HTTPS 网关。
    static var amapWebKey: String {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--moto-reset-amap-key") {
            UserDefaults.standard.removeObject(forKey: AmapDirectConfiguration.defaultsKey)
        }
        #endif
        return AmapDirectConfiguration.resolvedKey()
    }

    /// 可选：在线底图瓦片网关；未配置时仅使用内置及已下载离线地图。
    static var gatewayBaseURL: URL {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--moto-reset-gateway") {
            UserDefaults.standard.removeObject(forKey: GatewayConfiguration.defaultsKey)
        }
        #endif
        return GatewayConfiguration.resolvedURL(
            bundledAddress: Bundle.main.object(forInfoDictionaryKey: "MOTOGPSGatewayBaseURL") as? String
        ) ?? URL(string: "https://example.invalid/moto-gps/api/")!
    }
}
