import SwiftUI
import AVFoundation
import Accelerate
import CoreImage
import Vision

struct SSTVDecoder {
    // Martin 1 specific constants
    static let SAMPLE_RATE: Double = 44100.0
    static let SYNC_PULSE_FREQ: Double = 1200.0  // Hz
    static let SYNC_PULSE_DURATION: Double = 0.004896  // seconds
    static let LINE_DURATION: Double = 0.146432  // seconds
    
    // Buffer management
    static var audioBuffer: [Float] = []
    static var isProcessing = false
    static var currentLine = 0
    
    // Martin 1 specific dimensions
    static let LINE_WIDTH = 320
    static let LINE_HEIGHT = 256
    
//    static func decodeImage(from audioData: [Float]) -> CGImage? {
//        var pixels = [[UInt8]](repeating: [UInt8](repeating: 0, count: LINE_WIDTH * 3), count: LINE_HEIGHT)
//        let samplesPerLine = Int(LINE_DURATION * SAMPLE_RATE)
//        
//        // Sync detection
//        var lineStart = findNextSyncPulse(in: audioData, startFrom: 0)
//        
//        for line in 0..<LINE_HEIGHT {
//            guard lineStart + samplesPerLine < audioData.count else { break }
//            
//            // Process RGB components
//            let lineData = Array(audioData[lineStart..<(lineStart + samplesPerLine)])
//            let samplesPerPixel = samplesPerLine / LINE_WIDTH
//            
//            for x in 0..<LINE_WIDTH {
//                let pixelStart = x * samplesPerPixel
//                let pixelData = Array(lineData[pixelStart..<(pixelStart + samplesPerPixel)])
//                
//                let frequency = detectFrequency(from: pixelData)
//                
//                // Martin 1 frequency mapping:
//                // Green: 1500Hz - black to 2300Hz - white
//                // Blue:  2300Hz - black to 3100Hz - white
//                // Red:   1500Hz - black to 2300Hz - white
//                
//                
//                
//                pixels[line][x * 3] = mapFrequencyToColor(frequency, range: (1500.0, 2300.0))     // Red
//                pixels[line][x * 3 + 1] = mapFrequencyToColor(frequency, range: (1500.0, 2300.0)) // Green
//                pixels[line][x * 3 + 2] = mapFrequencyToColor(frequency, range: (2300.0, 3100.0)) // Blue
//            }
//            
//            // Find next sync pulse for the next line
//            lineStart = findNextSyncPulse(in: audioData, startFrom: lineStart + samplesPerLine)
//            if lineStart == -1 { break }  // No more sync pulses found
//        }
//        
//        return createCGImage(from: pixels, width: LINE_WIDTH, height: LINE_HEIGHT)
//    }
    
    static func decodeImage(from audioData: [Float]) -> CGImage? {
        var pixels = [[UInt8]](repeating: [UInt8](repeating: 0, count: LINE_WIDTH * 3), count: LINE_HEIGHT)
        let samplesPerLine = Int(LINE_DURATION * SAMPLE_RATE)
        
        // Sync detection
        var lineStart = findNextSyncPulse(in: audioData, startFrom: 0)
        
        for line in 0..<LINE_HEIGHT {
            // Check if lineStart is valid
            guard lineStart >= 0 else {
                print("Invalid lineStart: \(lineStart). Exiting.")
                break
            }
            
            // Ensure the range is within bounds
            guard lineStart + samplesPerLine < audioData.count else {
                print("Line exceeds audioData bounds. Exiting.")
                break
            }
            
            // Extract the line data
            let lineData = Array(audioData[lineStart..<(lineStart + samplesPerLine)])
            let samplesPerPixel = samplesPerLine / LINE_WIDTH
            
            for x in 0..<LINE_WIDTH {
                let pixelStart = x * samplesPerPixel
                
                // Check if pixelStart is within lineData bounds
                guard pixelStart + samplesPerPixel <= lineData.count else {
                    print("Pixel range out of bounds: \(pixelStart)..<(pixelStart + samplesPerPixel). Skipping pixel.")
                    continue
                }
                
                let pixelData = Array(lineData[pixelStart..<(pixelStart + samplesPerPixel)])
                let frequency = detectFrequency(from: pixelData)
                
                // Map frequencies to RGB channels
                pixels[line][x * 3] = mapFrequencyToColor(frequency, range: (1500.0, 2300.0))     // Red
                pixels[line][x * 3 + 1] = mapFrequencyToColor(frequency, range: (1500.0, 2300.0)) // Green
                pixels[line][x * 3 + 2] = mapFrequencyToColor(frequency, range: (2300.0, 3100.0)) // Blue
            }
            
            // Find next sync pulse for the next line
            lineStart = findNextSyncPulse(in: audioData, startFrom: lineStart + samplesPerLine)
            if lineStart == -1 {
                print("No more sync pulses found. Exiting.")
                break
            }
        }
        
        return createCGImage(from: pixels, width: LINE_WIDTH, height: LINE_HEIGHT)
    }
    
    private static func findNextSyncPulse(in audioData: [Float], startFrom: Int) -> Int {
        let syncPulseSamples = Int(SYNC_PULSE_DURATION * SAMPLE_RATE)
        let searchWindow = min(startFrom + 2000, audioData.count - syncPulseSamples)
        
        for i in startFrom..<searchWindow {
            let samples = Array(audioData[i..<(i + syncPulseSamples)])
            let frequency = detectFrequency(from: samples)
            
            // Check if frequency matches sync pulse (with tolerance)
            if abs(frequency - SYNC_PULSE_FREQ) < 100 {
                return i + syncPulseSamples  // Return position after sync pulse
            }
        }
        
        return -1  // No sync pulse found
    }
    
    private static func detectFrequency(from samples: [Float]) -> Double {
        guard samples.count >= 256 else { return 0.0 }
        
        var real = [Float](repeating: 0.0, count: samples.count)
        var imaginary = [Float](repeating: 0.0, count: samples.count)
        
        // Apply Hanning window
        vDSP_hann_window(&real, vDSP_Length(samples.count), Int32(vDSP_HANN_NORM))
        vDSP_vmul(samples, 1, real, 1, &real, 1, vDSP_Length(samples.count))
        
        var splitComplex = DSPSplitComplex(realp: &real, imagp: &imaginary)
        let log2n = vDSP_Length(log2(Double(samples.count)))
        
        guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return 0.0 }
        defer { vDSP_destroy_fftsetup(fftSetup) }
        
        vDSP_fft_zip(fftSetup, &splitComplex, 1, log2n, FFTDirection(kFFTDirection_Forward))
        
        // Calculate magnitude spectrum
        var magnitudes = [Float](repeating: 0.0, count: samples.count / 2)
        for i in 0..<samples.count/2 {
            magnitudes[i] = sqrt(real[i] * real[i] + imaginary[i] * imaginary[i])
        }
        
        // Find peak frequency
        if let maxIndex = magnitudes.indices.max(by: { magnitudes[$0] < magnitudes[$1] }) {
            return Double(maxIndex) * SAMPLE_RATE / Double(samples.count)
        }
        
        return 0.0
    }
    
    private static func mapFrequencyToColor(_ frequency: Double, range: (Double, Double)) -> UInt8 {
        let (minFreq, maxFreq) = range
        let normalized = (frequency - minFreq) / (maxFreq - minFreq)
        return UInt8(max(0, min(255, normalized * 255.0)))
    }
    
    private static func createCGImage(from pixels: [[UInt8]], width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        
        let bytesPerRow = width * 3
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)
        
        let flatPixels = pixels.flatMap { $0 }
        let data = NSMutableData(bytes: flatPixels, length: flatPixels.count)
        
        guard let context = CGContext(
            data: data.mutableBytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }
        
        return context.makeImage()
    }
    
    static func handleAudioData(_ newAudioData: [Float]) {
        guard !isProcessing else { return }
        
        audioBuffer.append(contentsOf: newAudioData)
        let requiredSamples = Int(LINE_DURATION * SAMPLE_RATE) * LINE_HEIGHT + 1000 // Extra samples for sync detection
        
        if audioBuffer.count >= requiredSamples {
            isProcessing = true
            if let image = decodeImage(from: audioBuffer) {
                // Send image to UI here
                NotificationCenter.default.post(name: .init("SSTVImageDecoded"), object: image)
            }
            audioBuffer.removeAll()
            isProcessing = false
        }
    }
}
