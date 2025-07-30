import SwiftUI
import RealityKit

/// Presents the immersive 3D content.  The view model is supplied from the
/// application so that it can also be shared with other scenes (for example
/// the control panel window).  This view is responsible solely for loading
/// content and displaying error overlays.  The control panel itself is shown
/// in a separate window that the user can reposition.
struct ImmersiveView: View {
    @ObservedObject var viewModel: STLViewerViewModel

    var body: some View {
        RealityView { content in
            await viewModel.setupContent(content)
        }
        .task {
            // Debug bundle contents
            viewModel.debugBundleContents()
            
            // Load from the selected file URL
            if let fileURL = FileURLManager.shared.selectedFileURL {
                await viewModel.loadAnatomyModelFromFile(fileURL)
            } else {
                // Load the first bundled model by default
                if let firstModel = STLViewerViewModel.bundledModels.first {
                    print("Attempting to load bundled model: \(firstModel.name)")
                    await viewModel.loadBundledModel(firstModel)
                } else {
                    print("No bundled models available")
                }
            }
        }
        .gesture(
            DragGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    // Move the entity being dragged
                    value.entity.position = value.convert(value.location3D, from: .local, to: value.entity.parent!)
                }
        )
        .gesture(
            RotateGesture3D()
                .targetedToAnyEntity()
                .onChanged { value in
                    // Reduce rotation sensitivity by scaling the angle
                    let quatd = value.rotation.quaternion
                    let axis = simd_normalize(simd_float3(Float(quatd.imag.x), Float(quatd.imag.y), Float(quatd.imag.z)))
                    let angle = Float(quatd.angle) * 0.2 // Sensitivity factor (lower = less sensitive)
                    let quatf = simd_quatf(angle: angle, axis: axis)
                    value.entity.orientation = quatf * value.entity.orientation
                }
        )
        .gesture(
            MagnifyGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    // Pinch to scale the entity (handle/model)
                    let newScale = max(0.05, min(5.0, value.entity.scale.x * Float(value.magnification)))
                    value.entity.scale = SIMD3<Float>(repeating: newScale)
                }
        )
        .overlay(alignment: .bottom) {
            // Only display the error overlay within the immersive view.  The
            // control panel itself is presented in its own window.
            if let error = viewModel.loadError {
                Text(error)
                    .foregroundColor(.white)
                    .padding()
                    .background(Color.red.opacity(0.8))
                    .cornerRadius(10)
            }
        }
    }
}
