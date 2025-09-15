import SwiftUI
import AVFoundation
import Accelerate

struct ContentView: View {
    @State private var decodedImage: Image?
    @State private var audioEngine: AVAudioEngine?
    @State private var isRecording = false
    @State private var audioData: [Float] = []
    @State private var statusMessage = "Naciśnij START aby dekodować"
    @State private var signalStrength: CGFloat = 0
    @State private var timeRemaining: Int = 10
    @State private var showSettings = false
    @State private var selectedMode = "Martin 1"
    
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private let modes = ["Martin 1", "Martin 2", "Scottie 1", "Scottie 2", "Robot 36"]
    
    var body: some View {
        ZStack {
            // Gradient background
            LinearGradient(gradient: Gradient(colors: [Color(hex: "1a1a1a"), Color(hex: "2d3436")]),
                          startPoint: .top,
                          endPoint: .bottom)
                .ignoresSafeArea()
            
            VStack(spacing: 20) {
                // Top toolbar
                HStack {
                    Text("SSTV Decoder")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                    
                    Spacer()
                    
                    Button(action: { showSettings.toggle() }) {
                        Image(systemName: "gear")
                            .font(.title2)
                            .foregroundColor(.white)
                    }
                }
                .padding()
                
                // Main image view
                ZStack {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(Color(hex: "2d3436"))
                        .shadow(color: .black.opacity(0.3), radius: 10)
                    
                    if let image = decodedImage {
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                    } else {
                        VStack {
                            Image(systemName: "waveform")
                                .font(.system(size: 60))
                                .foregroundColor(.gray)
                            Text("Brak sygnału")
                                .foregroundColor(.gray)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 300)
                
                // Signal visualization
                VStack(spacing: 8) {
                    HStack {
                        Text("Siła sygnału")
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(Int(signalStrength * 100))%")
                            .foregroundColor(.white)
                    }
                    
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color.gray.opacity(0.3))
                            
                            RoundedRectangle(cornerRadius: 5)
                                .fill(
                                    LinearGradient(
                                        gradient: Gradient(colors: [Color.blue, Color.green]),
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: geometry.size.width * signalStrength)
                                .animation(.easeInOut, value: signalStrength)
                        }
                    }
                    .frame(height: 10)
                }
                .padding()
                
                // Status and controls
                VStack(spacing: 15) {
                    if isRecording {
                        Text("\(timeRemaining)s")
                            .font(.largeTitle)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                    }
                    
                    Text(statusMessage)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                    
                    Button(action: isRecording ? stopRecording : startSSTVDecode) {
                        HStack(spacing: 15) {
                            Image(systemName: isRecording ? "stop.circle.fill" : "play.circle.fill")
                                .font(.title2)
                            Text(isRecording ? "STOP" : "START SSTV DEKODER")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(isRecording ? Color.red : Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(15)
                        .shadow(color: (isRecording ? Color.red : Color.blue).opacity(0.3),
                               radius: 10, x: 0, y: 5)
                    }
                }
                .padding()
            }
            .padding()
        }
        .sheet(isPresented: $showSettings) {
            NavigationView {
                Form {
                    Section(header: Text("Tryb SSTV")) {
                        Picker("Wybierz tryb", selection: $selectedMode) {
                            ForEach(modes, id: \.self) { mode in
                                Text(mode)
                            }
                        }
                    }
                }
                .navigationTitle("Ustawienia")
            }
        }
        .onReceive(timer) { _ in
            if isRecording {
                timeRemaining = max(0, timeRemaining - 1)
                signalStrength = CGFloat(Double.random(in: 0.3...0.9)) // Przykładowa wartość
                if timeRemaining == 0 {
                    stopRecording()
                }
            }
        }
    }
    
    
    private func setupAudioRecording() {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        
        audioData.removeAll()
        
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: recordingFormat) { buffer, _ in
            let channelData = buffer.floatChannelData?[0]
            let frameLength = Int(buffer.frameLength)
            let audioBuffer = Array(UnsafeBufferPointer(start: channelData, count: frameLength))
            
            audioData.append(contentsOf: audioBuffer)
        }
        
        do {
            try engine.start()
            audioEngine = engine
            
            // Automatyczne zatrzymanie po 10 sekundach
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                stopRecording()
            }
        } catch {
            statusMessage = "Błąd: \(error.localizedDescription)"
        }
    }

    private func stopRecording() {
        guard let audioEngine = audioEngine else { return }
        
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        isRecording = false
        signalStrength = 0 // Reset signal strength
        
        if let cgImage = SSTVDecoder.decodeImage(from: audioData) {
            decodedImage = Image(cgImage, scale: 1.0, label: Text("Dekodowany obraz"))
            statusMessage = "Obraz zdekodowany!"
        } else {
            statusMessage = "Nie udało się zdekodować obrazu"
        }
    }
    
    // Helpers
    private func startSSTVDecode() {
        timeRemaining = 10
        statusMessage = "Dekodowanie... Nagraj sygnał SSTV"
        isRecording = true
        setupAudioRecording()
    }
}

// Helper dla kolorów hex
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
