import SwiftUI
import RealityKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var showImmersiveSpace = false
    @State private var immersiveSpaceIsShown = false
    @State private var selectedFileURL: URL?
    @State private var isFilePickerPresented = false
    @State private var errorMessage: String?
    
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace
    
    var body: some View {
        VStack(spacing: 30) {
            Text("Anatomy Viewer")
                .font(.largeTitle)
                .bold()
            
            // File selection section
            VStack(spacing: 15) {
                if let url = selectedFileURL {
                    VStack {
                        Text("Selected File:")
                            .font(.headline)
                        Text(url.lastPathComponent)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        // File size info
                        if let fileSize = getFileSize(url: url) {
                            Text("Size: \(fileSize)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding()
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(10)
                } else {
                    Text("No file selected")
                        .foregroundColor(.secondary)
                }
                
                Button("Select USDZ File") {
                    isFilePickerPresented = true
                }
                .buttonStyle(.borderedProminent)
                
                if let error = errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .font(.caption)
                }
            }
            
            Divider()
            
            Toggle("Show 3D Anatomy", isOn: $showImmersiveSpace)
                .toggleStyle(.button)
                .font(.title2)
                .padding()
                .buttonStyle(.borderedProminent)
                .disabled(selectedFileURL == nil)
        }
        .padding()
        .fileImporter(
            isPresented: $isFilePickerPresented,
            allowedContentTypes: [UTType(filenameExtension: "usdz")!],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    // Copy file to app's documents directory for persistent access
                    copyFileToDocuments(url: url)
                }
            case .failure(let error):
                errorMessage = "File selection error: \(error.localizedDescription)"
            }
        }
        .onChange(of: showImmersiveSpace) { _, newValue in
            Task { @MainActor in
                if newValue {
                    // Pass the file URL to the immersive space
                    if let url = selectedFileURL {
                        FileURLManager.shared.selectedFileURL = url
                    }
                    
                    switch await openImmersiveSpace(id: "ImmersiveSpace") {
                    case .opened:
                        immersiveSpaceIsShown = true
                    case .error, .userCancelled:
                        fallthrough
                    @unknown default:
                        immersiveSpaceIsShown = false
                        DispatchQueue.main.async { showImmersiveSpace = false }
                    }
                } else if immersiveSpaceIsShown {
                    await dismissImmersiveSpace()
                    immersiveSpaceIsShown = false
                }
            }
        }
    }
    
    private func getFileSize(url: URL) -> String? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let fileSize = attributes[FileAttributeKey.size] as? Int64 {
                let formatter = ByteCountFormatter()
                formatter.countStyle = .file
                return formatter.string(fromByteCount: fileSize)
            }
        } catch {
            print("Error getting file size: \(error)")
        }
        return nil
    }
    
    private func copyFileToDocuments(url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            errorMessage = "Cannot access file"
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        
        do {
            let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let destinationURL = documentsPath.appendingPathComponent(url.lastPathComponent)
            
            // Remove existing file if present
            try? FileManager.default.removeItem(at: destinationURL)
            
            // Copy file
            try FileManager.default.copyItem(at: url, to: destinationURL)
            selectedFileURL = destinationURL
            errorMessage = nil
            
            print("File copied to: \(destinationURL)")
        } catch {
            errorMessage = "Failed to copy file: \(error.localizedDescription)"
        }
    }
}

// Simple file manager to share the selected file URL
class FileURLManager {
    static let shared = FileURLManager()
    var selectedFileURL: URL?
}
