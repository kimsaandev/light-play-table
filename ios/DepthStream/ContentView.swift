import SwiftUI

struct ContentView: View {
    @StateObject private var s = Streamer()
    @State private var dim = false
    @State private var fps = 30

    var body: some View {
        VStack(spacing: 16) {
            Text("깊이 스트림").font(.largeTitle.bold())
            if !s.supported {
                Text("이 기기에는 LiDAR가 없습니다.\niPhone 12 Pro 이상(Pro 모델) 또는 iPad Pro가 필요합니다.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.red)
            }
            VStack(spacing: 4) {
                Text("PC에서 입력할 주소").font(.headline).foregroundColor(.secondary)
                Text("\(s.address)").font(.system(size: 36, weight: .bold, design: .monospaced))
                Text("포트 \(String(s.port))").font(.title3.monospaced()).foregroundColor(.secondary)
            }
            Text(s.status).font(.title3)
            Text("연결된 PC \(s.clients)대 · \(Int(s.fps.rounded())) fps").foregroundColor(.secondary)
            Picker("프레임", selection: $fps) {
                Text("15 fps").tag(15)
                Text("30 fps").tag(30)
                Text("60 fps").tag(60)
            }
            .pickerStyle(.segmented)
            .onChange(of: fps) { v in s.setFPS(v) }
            if let img = s.preview {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 300)
                    .cornerRadius(8)
            }
            Toggle("화면 어둡게 (발열·배터리 절약)", isOn: $dim)
                .onChange(of: dim) { v in UIScreen.main.brightness = v ? 0.02 : 0.6 }
            Text("폰을 테이블 위쪽에 고정해 테이블 전체가 보이게 두세요.\n같은 Wi-Fi의 PC에서 DepthSensor.cmd를 실행합니다.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            Spacer(minLength: 0)
        }
        .padding()
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true  // 화면 꺼짐 방지
            s.start()
        }
    }
}
