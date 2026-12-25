import ARKit
import Compression
import Network
import UIKit

/// LiDAR 깊이 스트리머.
/// ARKit sceneDepth(256x192, m) → mm uint16 + 신뢰도 + 흑백 카메라 영상을 압축해서
/// TCP 서버(포트 9090)에 접속한 PC 모두에게 보낸다.
///
/// 프레임 형식 (리틀 엔디언):
///   "DPT1" (4바이트) | 헤더 길이 uint32 | 헤더 JSON(UTF-8) | 깊이 | 신뢰도 | 흑백
///   헤더: w,h (깊이 크기), fx,fy,cx,cy (깊이 해상도 기준 내부 파라미터), ts (초),
///         dl,cl,gl (각 부분 바이트 수, 0이면 없음), gw,gh (흑백 크기), enc ("deflate" = 헤더 없는 raw DEFLATE)
///   깊이: uint16 mm (0 = 값 없음), 신뢰도: uint8 0/1/2, 흑백: uint8
final class Streamer: NSObject, ObservableObject, ARSessionDelegate {
    @Published var status = "준비 중"
    @Published var clients = 0
    @Published var fps: Double = 0
    @Published var preview: UIImage?
    @Published var address = "-"
    @Published var targetFPS = 30
    let supported = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    let port: UInt16 = 9090

    private final class Client {
        let conn: NWConnection
        var pending = 0
        init(_ c: NWConnection) { conn = c }
    }

    private let session = ARSession()
    private let queue = DispatchQueue(label: "depth.stream", qos: .userInitiated)
    private var listener: NWListener?
    private var clientMap: [ObjectIdentifier: Client] = [:]
    private var lastSent: TimeInterval = 0
    private var frameNo = 0
    private var fpsCount = 0
    private var fpsT0 = Date()
    private var fpsLimit = 30  // queue 에서 읽는 사본

    // 흑백 영상 크기 (보정 때 투사된 색깔 점을 PC에서 클릭하는 용도)
    private let gw = 384, gh = 288

    func start() {
        address = Streamer.wifiAddress() ?? "Wi-Fi 연결 필요"
        guard supported else {
            status = "이 기기에는 LiDAR가 없습니다"
            return
        }
        startServer()
        let cfg = ARWorldTrackingConfiguration()
        var sem: ARConfiguration.FrameSemantics = [.sceneDepth]
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            sem.insert(.smoothedSceneDepth)  // 떨림이 적은 깊이
        }
        cfg.frameSemantics = sem
        // 가장 작은 영상 크기 (발열·전력 절약. 깊이 해상도는 같음)
        if let f = ARWorldTrackingConfiguration.supportedVideoFormats
            .min(by: { $0.imageResolution.width < $1.imageResolution.width }) {
            cfg.videoFormat = f
        }
        session.delegate = self
        session.delegateQueue = queue
        session.run(cfg)
        status = "PC 연결 기다리는 중"
    }

    func setFPS(_ v: Int) {
        targetFPS = v
        queue.async { self.fpsLimit = v }
    }

    // MARK: - 서버

    private func startServer() {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
                tcp.noDelay = true
            }
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] st in
                if case .failed(let e) = st {
                    DispatchQueue.main.async { self?.status = "서버 오류: \(e)" }
                }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            status = "서버를 열 수 없음: \(error)"
        }
    }

    private func accept(_ c: NWConnection) {
        let id = ObjectIdentifier(c)
        clientMap[id] = Client(c)
        c.stateUpdateHandler = { [weak self] st in
            switch st {
            case .failed, .cancelled:
                self?.queue.async {
                    self?.clientMap[id] = nil
                    self?.publishClients()
                }
            default:
                break
            }
        }
        c.start(queue: queue)
        receive(c)
        publishClients()
    }

    /// PC 쪽 연결이 끊긴 것을 알아채기 위한 수신 루프 (보내오는 내용은 무시)
    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] _, _, done, err in
            if done || err != nil {
                c.cancel()
                return
            }
            self?.receive(c)
        }
    }

    private func publishClients() {
        let n = clientMap.count
        DispatchQueue.main.async {
            self.clients = n
            self.status = n > 0 ? "보내는 중" : "PC 연결 기다리는 중"
        }
    }

    // MARK: - 프레임

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let ts = frame.timestamp
        if ts - lastSent < 1.0 / Double(fpsLimit) - 0.004 {
            return
        }
        guard let sd = frame.smoothedSceneDepth ?? frame.sceneDepth else { return }
        lastSent = ts
        frameNo += 1

        let dm = sd.depthMap
        let w = CVPixelBufferGetWidth(dm), h = CVPixelBufferGetHeight(dm)
        var mm = [UInt16](repeating: 0, count: w * h)
        CVPixelBufferLockBaseAddress(dm, .readOnly)
        if let base = CVPixelBufferGetBaseAddress(dm) {
            let rb = CVPixelBufferGetBytesPerRow(dm)
            for y in 0..<h {
                let row = (base + y * rb).assumingMemoryBound(to: Float32.self)
                for x in 0..<w {
                    let v = row[x]
                    mm[y * w + x] = (v.isFinite && v > 0) ? UInt16(min(v * 1000, 65535)) : 0
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(dm, .readOnly)

        var conf = [UInt8]()
        if let cm = sd.confidenceMap {
            conf = [UInt8](repeating: 0, count: w * h)
            CVPixelBufferLockBaseAddress(cm, .readOnly)
            if let base = CVPixelBufferGetBaseAddress(cm) {
                let rb = CVPixelBufferGetBytesPerRow(cm)
                for y in 0..<h {
                    let row = (base + y * rb).assumingMemoryBound(to: UInt8.self)
                    for x in 0..<w { conf[y * w + x] = row[x] }
                }
            }
            CVPixelBufferUnlockBaseAddress(cm, .readOnly)
        }

        // 흑백 영상은 3프레임에 한 번 (보정 때만 필요)
        var gray = [UInt8]()
        if frameNo % 3 == 0 {
            gray = Streamer.grayDownsample(frame.capturedImage, gw, gh)
        }

        // 내부 파라미터를 깊이 해상도로 환산
        let K = frame.camera.intrinsics
        let res = frame.camera.imageResolution
        let sx = Float(w) / Float(res.width), sy = Float(h) / Float(res.height)

        if frameNo % 6 == 0 {
            makePreview(mm, w, h)
        }
        if clientMap.isEmpty {
            countFPS()
            return
        }
        let dPart = Streamer.deflate(mm.withUnsafeBufferPointer { Data(buffer: $0) })
        let cPart = conf.isEmpty ? Data() : Streamer.deflate(Data(conf))
        let gPart = gray.isEmpty ? Data() : Streamer.deflate(Data(gray))
        let header: [String: Any] = [
            "w": w, "h": h,
            "fx": K[0][0] * sx, "fy": K[1][1] * sy, "cx": K[2][0] * sx, "cy": K[2][1] * sy,
            "ts": ts, "n": frameNo,
            "dl": dPart.count, "cl": cPart.count, "gl": gPart.count, "gw": gw, "gh": gh,
            "enc": "deflate",
        ]
        guard let hj = try? JSONSerialization.data(withJSONObject: header) else { return }
        var packet = Data("DPT1".utf8)
        var hl = UInt32(hj.count).littleEndian
        packet.append(Data(bytes: &hl, count: 4))
        packet.append(hj)
        packet.append(dPart)
        packet.append(cPart)
        packet.append(gPart)

        for cl in clientMap.values where cl.pending < 2 {  // 느린 연결은 프레임을 건너뜀 (지연 쌓임 방지)
            cl.pending += 1
            cl.conn.send(content: packet, completion: .contentProcessed { [weak self] _ in
                self?.queue.async { cl.pending -= 1 }
            })
        }
        countFPS()
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.status = "ARKit 오류: \(error.localizedDescription)" }
    }

    private func countFPS() {
        fpsCount += 1
        let dt = Date().timeIntervalSince(fpsT0)
        if dt >= 1.0 {
            let v = Double(fpsCount) / dt
            fpsCount = 0
            fpsT0 = Date()
            DispatchQueue.main.async { self.fps = v }
        }
    }

    // MARK: - 도우미

    /// YCbCr 카메라 영상의 밝기(Y) 평면을 작은 흑백으로
    static func grayDownsample(_ img: CVPixelBuffer, _ ow: Int, _ oh: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: ow * oh)
        CVPixelBufferLockBaseAddress(img, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(img, .readOnly) }
        guard CVPixelBufferGetPlaneCount(img) >= 1,
              let base = CVPixelBufferGetBaseAddressOfPlane(img, 0) else { return out }
        let W = CVPixelBufferGetWidthOfPlane(img, 0), H = CVPixelBufferGetHeightOfPlane(img, 0)
        let rb = CVPixelBufferGetBytesPerRowOfPlane(img, 0)
        let p = base.assumingMemoryBound(to: UInt8.self)
        for y in 0..<oh {
            let sy = min(H - 1, y * H / oh)
            for x in 0..<ow {
                let sx = min(W - 1, x * W / ow)
                out[y * ow + x] = p[sy * rb + sx]
            }
        }
        return out
    }

    /// 헤더 없는 raw DEFLATE (파이썬: zlib.decompress(b, -15)). 실패하면 빈 Data
    static func deflate(_ data: Data) -> Data {
        if data.isEmpty { return data }
        let cap = data.count + 4096
        var dst = Data(count: cap)
        let n = dst.withUnsafeMutableBytes { d -> Int in
            data.withUnsafeBytes { s -> Int in
                compression_encode_buffer(
                    d.bindMemory(to: UInt8.self).baseAddress!, cap,
                    s.bindMemory(to: UInt8.self).baseAddress!, data.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        dst.count = n
        return dst
    }

    /// 깊이 미리보기 (가까울수록 밝게)
    private func makePreview(_ mm: [UInt16], _ w: Int, _ h: Int) {
        var px = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let v = mm[i]
            if v > 0 {
                let d = Float(v) / 1000
                px[i] = UInt8(max(0, min(255, (2.5 - d) / 2.2 * 255)))
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                               provider: provider, decode: nil, shouldInterpolate: false,
                               intent: .defaultIntent) else { return }
        // 센서는 가로 방향이라 세로 화면에 맞게 돌려서 보여줌
        let img = UIImage(cgImage: cg, scale: 1, orientation: .right)
        DispatchQueue.main.async { self.preview = img }
    }

    /// Wi-Fi(en0) IPv4 주소
    static func wifiAddress() -> String? {
        var addr: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let ifa = cur.pointee
            if ifa.ifa_addr.pointee.sa_family == UInt8(AF_INET), String(cString: ifa.ifa_name) == "en0" {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(ifa.ifa_addr, socklen_t(ifa.ifa_addr.pointee.sa_len),
                            &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                addr = String(cString: host)
            }
            p = ifa.ifa_next
        }
        return addr
    }
}
