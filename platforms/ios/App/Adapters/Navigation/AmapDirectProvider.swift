import Foundation
import MotoNavigationCore

// MARK: - 高德 Key 配置（与 MotoNav 小程序一致：Key 直接保存在 App 内，无需自建 HTTPS 网关）

enum AmapDirectConfiguration {
    static let defaultsKey = "MotoGPS.AMapWebKey.v1"
    static let bundledKeyInfoKey = "MOTOGPSAMapWebKey"
    static let endpoint = "https://restapi.amap.com"

    static func resolvedKey(defaults: UserDefaults = .standard, bundle: Bundle = .main) -> String {
        if let saved = defaults.string(forKey: defaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty {
            return saved
        }
        if let bundled = bundle.object(forInfoDictionaryKey: bundledKeyInfoKey) as? String {
            return bundled.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    @discardableResult
    static func save(_ key: String, defaults: UserDefaults = .standard) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(trimmed, forKey: defaultsKey)
        return trimmed
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

enum AmapDirectError: LocalizedError {
    case missingKey
    case invalidEndpoint
    case rejected(code: String, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingKey:
            "请先在设置中填写高德 Web 服务 Key"
        case .invalidEndpoint:
            "高德服务地址无效"
        case let .rejected(code, message):
            "高德返回错误：\(message)（\(code)）"
        case .invalidResponse:
            "高德返回了无法识别的数据"
        }
    }
}

// MARK: - WGS84 / GCJ-02 坐标转换（移植自 backend/src/coordinates.js）

enum AmapCoordinateConverter {
    private static let pi = Double.pi
    private static let earthAxisM = 6_378_245.0
    private static let eccentricitySquared = 0.006693421622965943

    static func isOutsideGcj02Coverage(longitudeDeg: Double, latitudeDeg: Double) -> Bool {
        longitudeDeg < 72.004 || longitudeDeg > 137.8347 ||
            latitudeDeg < 0.8293 || latitudeDeg > 55.8271
    }

    private static func transformLatitude(_ lng: Double, _ lat: Double) -> Double {
        var result = -100.0 + 2.0 * lng + 3.0 * lat + 0.2 * lat * lat +
            0.1 * lng * lat + 0.2 * sqrt(abs(lng))
        result += ((20.0 * sin(6.0 * lng * pi) + 20.0 * sin(2.0 * lng * pi)) * 2.0) / 3.0
        result += ((20.0 * sin(lat * pi) + 40.0 * sin((lat / 3.0) * pi)) * 2.0) / 3.0
        result += ((160.0 * sin((lat / 12.0) * pi) + 320.0 * sin((lat * pi) / 30.0)) * 2.0) / 3.0
        return result
    }

    private static func transformLongitude(_ lng: Double, _ lat: Double) -> Double {
        var result = 300.0 + lng + 2.0 * lat + 0.1 * lng * lng +
            0.1 * lng * lat + 0.1 * sqrt(abs(lng))
        result += ((20.0 * sin(6.0 * lng * pi) + 20.0 * sin(2.0 * lng * pi)) * 2.0) / 3.0
        result += ((20.0 * sin(lng * pi) + 40.0 * sin((lng / 3.0) * pi)) * 2.0) / 3.0
        result += ((150.0 * sin((lng / 12.0) * pi) + 300.0 * sin((lng / 30.0) * pi)) * 2.0) / 3.0
        return result
    }

    static func wgs84ToGcj02(_ point: WGS84Point) -> GCJ02Point {
        let lng = point.longitudeDeg
        let lat = point.latitudeDeg
        guard point.isValid else { return GCJ02Point(longitudeDeg: lng, latitudeDeg: lat) }
        guard !isOutsideGcj02Coverage(longitudeDeg: lng, latitudeDeg: lat) else {
            return GCJ02Point(longitudeDeg: lng, latitudeDeg: lat)
        }

        let lngOffset = lng - 105.0
        let latOffset = lat - 35.0
        var latDelta = transformLatitude(lngOffset, latOffset)
        var lngDelta = transformLongitude(lngOffset, latOffset)
        let radLat = (lat / 180.0) * pi
        var magic = sin(radLat)
        magic = 1 - eccentricitySquared * magic * magic
        let sqrtMagic = sqrt(magic)
        latDelta = (latDelta * 180.0) /
            (((earthAxisM * (1 - eccentricitySquared)) / (magic * sqrtMagic)) * pi)
        lngDelta = (lngDelta * 180.0) /
            ((earthAxisM / sqrtMagic) * cos(radLat) * pi)
        return GCJ02Point(longitudeDeg: lng + lngDelta, latitudeDeg: lat + latDelta)
    }

    /// GCJ-02 没有解析逆变换，用 32 次二分逼近（与网关算法一致）。
    static func gcj02ToWgs84(longitudeDeg: Double, latitudeDeg: Double) -> WGS84Point {
        guard longitudeDeg.isFinite && latitudeDeg.isFinite else {
            return WGS84Point(longitudeDeg: longitudeDeg, latitudeDeg: latitudeDeg)
        }
        guard !isOutsideGcj02Coverage(longitudeDeg: longitudeDeg, latitudeDeg: latitudeDeg) else {
            return WGS84Point(longitudeDeg: longitudeDeg, latitudeDeg: latitudeDeg)
        }

        var minLng = longitudeDeg - 0.02
        var maxLng = longitudeDeg + 0.02
        var minLat = latitudeDeg - 0.02
        var maxLat = latitudeDeg + 0.02
        var candidateLng = longitudeDeg
        var candidateLat = latitudeDeg

        for _ in 0 ..< 32 {
            candidateLng = (minLng + maxLng) / 2.0
            candidateLat = (minLat + maxLat) / 2.0
            let projected = wgs84ToGcj02(
                WGS84Point(longitudeDeg: candidateLng, latitudeDeg: candidateLat)
            )
            if projected.longitudeDeg < longitudeDeg {
                minLng = candidateLng
            } else {
                maxLng = candidateLng
            }
            if projected.latitudeDeg < latitudeDeg {
                minLat = candidateLat
            } else {
                maxLat = candidateLat
            }
        }
        return WGS84Point(longitudeDeg: candidateLng, latitudeDeg: candidateLat)
    }

    static func distanceMetres(from left: WGS84Point, to right: WGS84Point) -> Double {
        let rad = { $0 * pi / 180.0 }
        let lat1 = rad(left.latitudeDeg)
        let lat2 = rad(right.latitudeDeg)
        let latDelta = lat2 - lat1
        let lngDelta = rad(right.longitudeDeg - left.longitudeDeg)
        let halfLat = sin(latDelta / 2.0)
        let halfLng = sin(lngDelta / 2.0)
        let haversine = halfLat * halfLat + cos(lat1) * cos(lat2) * halfLng * halfLng
        let clamped = min(1.0, max(0.0, haversine))
        return 6_371_000.0 * 2.0 * atan2(sqrt(clamped), sqrt(1.0 - clamped))
    }
}

// MARK: - 高德 JSON 柔性字段（v5 接口的数字大多以字符串返回）

private struct FlexibleNumber: Decodable {
    let value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = 0
        } else if let string = try? container.decode(String.self) {
            value = Double(string.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        } else if let double = try? container.decode(Double.self) {
            value = double
        } else if let int = try? container.decode(Int.self) {
            value = Double(int)
        } else {
            value = 0
        }
    }
}

private struct AmapStatusEnvelope: Decodable {
    let status: String
    let infocode: String?
    let info: String?
}

private struct AmapRouteEnvelope: Decodable {
    let status: String
    let infocode: String?
    let route: AmapRoute?
}

private struct AmapRoute: Decodable {
    let paths: [AmapPath]?
}

private struct AmapPath: Decodable {
    let pathID: String?
    let distance: FlexibleNumber?
    let cost: AmapCost?
    let steps: [AmapStep]?
    let polyline: String?

    enum CodingKeys: String, CodingKey {
        case pathID = "path_id"
        case distance
        case cost
        case steps
        case polyline
    }
}

private struct AmapCost: Decodable {
    let duration: FlexibleNumber?
    let tolls: FlexibleNumber?
    let tollDistance: FlexibleNumber?
    let trafficLights: FlexibleNumber?

    enum CodingKeys: String, CodingKey {
        case duration
        case tolls
        case tollDistance = "toll_distance"
        case trafficLights = "traffic_lights"
    }
}

private struct AmapStep: Decodable {
    let instruction: String?
    let roadName: String?
    let road: String?
    let action: String?
    let assistantAction: String?
    let distance: FlexibleNumber?
    let stepDistance: FlexibleNumber?
    let cost: AmapCost?
    let duration: FlexibleNumber?
    let polyline: String?
    let navi: AmapNavi?
    let tmcs: [AmapTmc]?

    enum CodingKeys: String, CodingKey {
        case instruction
        case roadName = "road_name"
        case road
        case action
        case assistantAction = "assistant_action"
        case distance
        case stepDistance = "step_distance"
        case cost
        case duration
        case polyline
        case navi
        case tmcs
    }
}

private struct AmapNavi: Decodable {
    let action: String?
    let assistantAction: String?

    enum CodingKeys: String, CodingKey {
        case action
        case assistantAction = "assistant_action"
    }
}

private struct AmapTmc: Decodable {
    let tmcStatus: String?
    let status: String?
    let tmcDistance: FlexibleNumber?
    let distance: FlexibleNumber?
    let tmcPolyline: String?
    let polyline: String?

    enum CodingKeys: String, CodingKey {
        case tmcStatus = "tmc_status"
        case status
        case tmcDistance = "tmc_distance"
        case distance
        case tmcPolyline = "tmc_polyline"
        case polyline
    }
}

private struct AmapPlacesEnvelope: Decodable {
    let status: String
    let infocode: String?
    let pois: [AmapPOI]?
}

private struct AmapPOI: Decodable {
    let id: String?
    let name: String?
    let address: String?
    let cityname: String?
    let adname: String?
    let location: String?
    let navi: AmapPOINavi?
}

private struct AmapPOINavi: Decodable {
    let entrLocation: String?

    enum CodingKeys: String, CodingKey {
        case entrLocation = "entr_location"
    }
}

// MARK: - 路线/POI 转换（移植自 backend/src/amap-transformer.js 与 amap-places.js）

private enum AmapDirectTransformer {
    static func compact(_ value: String?, _ maximum: Int) -> String {
        String((value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximum))
    }

    static func rounded(_ value: Double, _ digits: Int = 2) -> Double {
        let factor = pow(10.0, Double(digits))
        return (value * factor).rounded() / factor
    }

    static func parsePolyline(_ text: String?) -> [GCJ02Point] {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var result: [GCJ02Point] = []
        for pair in text.split(separator: ";") {
            let parts = pair.split(separator: ",")
            guard parts.count == 2,
                  let lng = Double(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
                  let lat = Double(parts[1].trimmingCharacters(in: .whitespacesAndNewlines)),
                  (-180 ... 180).contains(lng), (-90 ... 90).contains(lat) else { continue }
            result.append(GCJ02Point(longitudeDeg: lng, latitudeDeg: lat))
        }
        return result
    }

    static func appendPolyline(_ target: inout [GCJ02Point], _ points: [GCJ02Point]) {
        for point in points {
            if target.last?.longitudeDeg != point.longitudeDeg || target.last?.latitudeDeg != point.latitudeDeg {
                target.append(point)
            }
        }
    }

    static func stepGeometry(_ step: AmapStep, stepDistanceM: Double) -> [GCJ02Point] {
        let points = parsePolyline(step.polyline)
        if points.count >= 2 || stepDistanceM == 0 { return points }

        var recovered: [GCJ02Point] = []
        var covered: Double = 0
        for tmc in step.tmcs ?? [] {
            let distance = tmc.tmcDistance?.value ?? tmc.distance?.value ?? 0
            if distance == 0 { continue }
            let fragment = parsePolyline(tmc.tmcPolyline ?? tmc.polyline)
            if fragment.count < 2 { return [] }
            appendPolyline(&recovered, fragment)
            covered += distance
        }
        return covered + 1 >= stepDistanceM ? recovered : []
    }

    static func mapManeuver(_ action: String?, _ assistant: String?) -> ManeuverType {
        let combined = "\(action ?? "") \(assistant ?? "")"
        if combined.contains("到达目的地") || combined.contains("到达") || combined.contains("目的地") { return .arrive }
        if combined.contains("驶出环岛") || combined.contains("离开环岛") || combined.contains("出环岛") { return .exit }
        if combined.contains("环岛") { return .roundabout }
        if combined.contains("右后方") || combined.contains("右转掉头") || combined.contains("向右掉头") { return .uTurnRight }
        if combined.contains("左后方") || combined.contains("掉头") { return .uTurnLeft }
        if combined.contains("右前方") || combined.contains("稍向右") || combined.contains("靠右") { return .slightRight }
        if combined.contains("左前方") || combined.contains("稍向左") || combined.contains("靠左") { return .slightLeft }
        if combined.contains("急向右") || combined.contains("大幅右转") { return .sharpRight }
        if combined.contains("急向左") || combined.contains("大幅左转") { return .sharpLeft }
        if combined.contains("右转") { return .right }
        if combined.contains("左转") { return .left }
        if combined.contains("直行") || combined.contains("沿") || combined.contains("前行") || combined.contains("继续") { return .`continue` }
        return .unknown
    }

    static func mapTraffic(_ status: String?) -> TrafficLevel {
        let text = (status ?? "").lowercased()
        if text.contains("严重拥堵") || text == "blocked" || text == "severe" { return .severe }
        if text.contains("拥堵") || text == "congested" { return .congested }
        if text.contains("缓行") || text == "slow" { return .slow }
        if text.contains("畅通") || text == "smooth" || text == "free" { return .freeFlow }
        return .unknown
    }

    static func roundaboutExit(_ action: String?, _ assistant: String?) -> Int {
        let text = "\(action ?? "") \(assistant ?? "")"
        if let range = text.range(of: "第\\s*(\\d{1,2})\\s*个?出口", options: .regularExpression),
           let match = text[range].range(of: "\\d{1,2}", options: .regularExpression) {
            return min(32, Int(text[match]) ?? 0)
        }
        return 0
    }

    static func appendTraffic(_ target: inout [TrafficSegment], _ segment: TrafficSegment) {
        if segment.endOffsetM <= segment.startOffsetM { return }
        if let previous = target.last,
           previous.level == segment.level,
           abs(previous.endOffsetM - segment.startOffsetM) < 0.01 {
            target[target.count - 1] = TrafficSegment(
                startOffsetM: previous.startOffsetM,
                endOffsetM: segment.endOffsetM,
                level: previous.level
            )
            return
        }
        target.append(segment)
    }

    /// 与固件 route_token 一致：route_id 的 FNV-1a 32-bit 字符串签名。
    private static func stableRouteID(_ path: AmapPath, totalDistanceM: Double, totalDurationS: Int) -> String {
        if let providerID = path.pathID, !providerID.isEmpty {
            return String("amap-\(providerID)".prefix(96))
        }
        var hash: UInt32 = 2_166_136_261
        let signature = "\(totalDistanceM):\(totalDurationS):\(path.polyline ?? "")"
        for byte in signature.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return String(format: "amap-%08x", hash)
    }

    static func transformPath(_ path: AmapPath, generatedAtMs: UInt64) throws -> RoutePlan {
        let steps = path.steps ?? []
        if steps.count > 512 {
            throw AmapDirectError.invalidResponse
        }

        var polyline: [GCJ02Point] = []
        var maneuvers: [RouteManeuver] = []
        var traffic: [TrafficSegment] = []
        var routeOffsetM: Double = 0
        var missingStepGeometry = false

        for (index, step) in steps.enumerated() {
            let stepDistanceM = max(0, step.stepDistance?.value ?? step.distance?.value ?? 0)
            let stepPoints = stepGeometry(step, stepDistanceM: stepDistanceM)
            if stepDistanceM > 0 && stepPoints.count < 2 { missingStepGeometry = true }
            appendPolyline(&polyline, stepPoints)

            let navi = step.navi
            let action = navi?.action ?? step.action ?? ""
            let assistantAction = navi?.assistantAction ?? step.assistantAction ?? ""
            maneuvers.append(
                RouteManeuver(
                    id: UInt32(index + 1),
                    type: mapManeuver(action, assistantAction),
                    routeOffsetM: rounded(routeOffsetM + stepDistanceM),
                    roadName: compact(step.roadName ?? step.road, 96),
                    instruction: compact(step.instruction, 256),
                    roundaboutExit: roundaboutExit(action, assistantAction)
                )
            )

            var tmcOffsetM = routeOffsetM
            for tmc in step.tmcs ?? [] {
                let segmentDistanceM = max(0, tmc.tmcDistance?.value ?? tmc.distance?.value ?? 0)
                let endOffsetM = tmcOffsetM + segmentDistanceM
                appendTraffic(&traffic, TrafficSegment(
                    startOffsetM: rounded(tmcOffsetM),
                    endOffsetM: rounded(endOffsetM),
                    level: mapTraffic(tmc.tmcStatus ?? tmc.status)
                ))
                tmcOffsetM = endOffsetM
            }
            routeOffsetM += stepDistanceM
        }

        if missingStepGeometry || polyline.count < 2 {
            let complete = parsePolyline(path.polyline)
            if complete.count < 2 && missingStepGeometry {
                throw AmapDirectError.invalidResponse
            }
            polyline = complete
        }
        guard polyline.count >= 2, polyline.count <= 8192, traffic.count <= 2048 else {
            throw AmapDirectError.invalidResponse
        }

        let totalDistanceM = rounded(max(0, path.distance?.value ?? routeOffsetM))
        let durationCandidate = path.cost?.duration?.value
        let stepDurationS = steps.reduce(0.0) { $0 + max(0, $1.cost?.duration?.value ?? $1.duration?.value ?? 0) }
        let totalDurationS = Int((durationCandidate ?? stepDurationS).rounded())

        return RoutePlan(
            routeID: stableRouteID(path, totalDistanceM: totalDistanceM, totalDurationS: totalDurationS),
            provider: "amap",
            coordinateSystem: "GCJ-02",
            generatedAtMs: generatedAtMs,
            totalDistanceM: totalDistanceM,
            totalDurationS: totalDurationS,
            polyline: polyline,
            maneuvers: maneuvers,
            traffic: traffic
        )
    }

    static func parseLocation(_ text: String?) -> GCJ02Point? {
        guard let text else { return nil }
        let parts = text.split(separator: ",")
        guard parts.count == 2,
              let lng = Double(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
              let lat = Double(parts[1].trimmingCharacters(in: .whitespacesAndNewlines)),
              (-180 ... 180).contains(lng), (-90 ... 90).contains(lat) else { return nil }
        return GCJ02Point(longitudeDeg: lng, latitudeDeg: lat)
    }
}

// MARK: - 直连高德路线 Provider（替代 HTTPS 网关）

final class AmapDirectRouteProvider: NavigationRouteProviding, @unchecked Sendable {
    private let key: String
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(key: String? = nil, session: URLSession = .shared) {
        self.key = key ?? AmapDirectConfiguration.resolvedKey()
        self.session = session
    }

    var isConfigured: Bool { !key.isEmpty }

    func route(for request: RouteRequest) async throws -> RouteEnvelope {
        let plans = try await fetchPlans(for: request)
        guard let first = plans.first else { throw AmapDirectError.invalidResponse }
        return RouteEnvelope(requestID: request.requestID, route: first)
    }

    func routeOptions(for request: RouteRequest) async throws -> [RoutePlan] {
        try await fetchPlans(for: request)
    }

    private func fetchPlans(for request: RouteRequest) async throws -> [RoutePlan] {
        guard !key.isEmpty else { throw AmapDirectError.missingKey }
        guard var components = URLComponents(string: AmapDirectConfiguration.endpoint + "/v5/direction/driving") else {
            throw AmapDirectError.invalidEndpoint
        }
        let origin = AmapCoordinateConverter.wgs84ToGcj02(request.origin)
        let destination = AmapCoordinateConverter.wgs84ToGcj02(request.destination)
        var items = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "origin", value: String(format: "%.6f,%.6f", origin.longitudeDeg, origin.latitudeDeg)),
            URLQueryItem(name: "destination", value: String(format: "%.6f,%.6f", destination.longitudeDeg, destination.latitudeDeg)),
            URLQueryItem(name: "strategy", value: "32"),
            URLQueryItem(name: "show_fields", value: "cost,polyline,navi,tmcs"),
        ]
        if let poiID = request.destinationPOIID, !poiID.isEmpty {
            items.append(URLQueryItem(name: "destination_id", value: poiID))
        }
        components.queryItems = items
        guard let url = components.url else { throw AmapDirectError.invalidEndpoint }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.timeoutInterval = 15
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw AmapDirectError.invalidResponse
        }
        guard let envelope = try? decoder.decode(AmapRouteEnvelope.self, from: data) else {
            throw AmapDirectError.invalidResponse
        }
        if envelope.status != "1" {
            let code = envelope.infocode ?? "UNKNOWN"
            let message = envelope.status == "0" ? "请求服务权限或 Key 无效" : "路线规划失败"
            throw AmapDirectError.rejected(code: code, message: message)
        }
        let paths = envelope.route?.paths ?? []
        let generatedAtMs = UInt64(max(0, Date().timeIntervalSince1970 * 1000))
        var plans: [RoutePlan] = []
        for path in paths.prefix(3) {
            if let plan = try? AmapDirectTransformer.transformPath(path, generatedAtMs: generatedAtMs),
               plan.polyline.count >= 2, plan.totalDistanceM > 0, plan.totalDurationS > 0,
               !plans.contains(where: { $0.routeID == plan.routeID }) {
                plans.append(plan)
            }
        }
        guard !plans.isEmpty else { throw AmapDirectError.invalidResponse }
        return plans
    }

    /// 设置页「测试连接」：用一条短路线验证 Key 是否可用。
    func verifyKey() async throws -> String {
        guard !key.isEmpty else { throw AmapDirectError.missingKey }
        let origin = WGS84Point(longitudeDeg: 113.271431, latitudeDeg: 23.135336)
        let destination = WGS84Point(longitudeDeg: 113.324520, latitudeDeg: 23.099994)
        let probe = RouteRequest(requestID: 1, origin: origin, destination: destination)
        let plans = try await fetchPlans(for: probe)
        return "高德 Key 可用，已返回 \(plans.count) 条候选路线"
    }
}

// MARK: - 直连高德地点搜索 Provider

final class AmapDirectPlaceProvider: @unchecked Sendable {
    private let key: String
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let maxResults = 12
    private let nearbyRadiusM = 50_000

    init(key: String? = nil, session: URLSession = .shared) {
        self.key = key ?? AmapDirectConfiguration.resolvedKey()
        self.session = session
    }

    var isConfigured: Bool { !key.isEmpty }

    func search(keywords: String, near origin: WGS84Point? = nil) async throws -> [PlaceSearchResult] {
        let query = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return [] }
        guard !key.isEmpty else { throw AmapDirectError.missingKey }

        if let origin, origin.isValid {
            let nearby = try await fetchPlaces(keywords: query, endpoint: "/v5/place/around", origin: origin)
            if !nearby.isEmpty { return nearby }
        }
        return try await fetchPlaces(keywords: query, endpoint: "/v5/place/text", origin: nil)
    }

    private func fetchPlaces(keywords: String, endpoint: String, origin: WGS84Point?) async throws -> [PlaceSearchResult] {
        guard var components = URLComponents(string: AmapDirectConfiguration.endpoint + endpoint) else {
            throw AmapDirectError.invalidEndpoint
        }
        var items = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "keywords", value: keywords),
            URLQueryItem(name: "page_size", value: String(maxResults)),
            URLQueryItem(name: "page_num", value: "1"),
            URLQueryItem(name: "show_fields", value: "navi"),
        ]
        if let origin, origin.isValid {
            let gcj = AmapCoordinateConverter.wgs84ToGcj02(origin)
            items.append(URLQueryItem(name: "location", value: String(format: "%.6f,%.6f", gcj.longitudeDeg, gcj.latitudeDeg)))
            items.append(URLQueryItem(name: "radius", value: String(nearbyRadiusM)))
            items.append(URLQueryItem(name: "sortrule", value: "weight"))
        }
        components.queryItems = items
        guard let url = components.url else { throw AmapDirectError.invalidEndpoint }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.timeoutInterval = 10
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw AmapDirectError.invalidResponse
        }
        guard let envelope = try? decoder.decode(AmapPlacesEnvelope.self, from: data) else {
            throw AmapDirectError.invalidResponse
        }
        if envelope.status != "1" {
            throw AmapDirectError.rejected(code: envelope.infocode ?? "UNKNOWN", message: "地点搜索失败")
        }

        var results: [PlaceSearchResult] = []
        for poi in envelope.pois ?? [] {
            guard let navigationLocation = AmapDirectTransformer.parseLocation(poi.navi?.entrLocation)
                    ?? AmapDirectTransformer.parseLocation(poi.location) else { continue }
            let wgs = AmapCoordinateConverter.gcj02ToWgs84(
                longitudeDeg: navigationLocation.longitudeDeg,
                latitudeDeg: navigationLocation.latitudeDeg
            )
            let city = AmapDirectTransformer.compact(poi.cityname, 32)
            let district = AmapDirectTransformer.compact(poi.adname, 32)
            let area = [city, district].filter { !$0.isEmpty }.joined(separator: " · ")
            let distance = origin.map {
                AmapCoordinateConverter.distanceMetres(from: $0, to: wgs)
            }
            results.append(PlaceSearchResult(
                id: AmapDirectTransformer.compact(poi.id, 64),
                name: AmapDirectTransformer.compact(poi.name, 96),
                address: AmapDirectTransformer.compact(poi.address, 160),
                city: city,
                district: district,
                displayArea: area,
                location: wgs,
                distanceM: distance
            ))
            if results.count >= maxResults { break }
        }
        return results
    }
}
